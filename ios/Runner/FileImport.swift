import Flutter
import UIKit
import UniformTypeIdentifiers

/// 选择器交给主线程，目录扫描和文件协调放在后台线程。
final class FileImport: NSObject, UIDocumentPickerDelegate {
  private let channel: FlutterMethodChannel
  private var reply: FlutterResult?
  private var job: ImportJob?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "leopard/file_import", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "start":
        guard self.job == nil, let args = call.arguments as? [String: Any],
              let path = args["destination"] as? String, !path.isEmpty,
              let folder = args["folder"] as? Bool,
              let scene = UIApplication.shared.connectedScenes.first(where: {
                $0.activationState == .foregroundActive
              }) as? UIWindowScene, var presenter = scene.keyWindow?.rootViewController else {
          result(FlutterError(code: "busy", message: "暂时无法开始导入", details: nil))
          return
        }
        while let next = presenter.presentedViewController { presenter = next }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: folder ? [.folder] : [.data], asCopy: false)
        picker.allowsMultipleSelection = !folder
        picker.delegate = self
        self.reply = result
        self.job = ImportJob(destination: URL(fileURLWithPath: path, isDirectory: true))
        presenter.present(picker, animated: true)
      case "cancel":
        self.job?.cancel()
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let job, !urls.isEmpty else { finish(nil); return }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try job.run(urls) { progress in
          DispatchQueue.main.async {
            if self.job === job { self.channel.invokeMethod("progress", arguments: progress) }
          }
        }
        DispatchQueue.main.async { self.finish(job.completed) }
      } catch {
        DispatchQueue.main.async {
          if job.cancelled { self.finish(nil); return }
          let code = (error as NSError).code
          NSLog("FileImport: %@", error.localizedDescription)
          let message = code == NSFileWriteOutOfSpaceError ? "存储空间不足" : "无法导入，请检查文件权限和可用空间"
          self.finish(FlutterError(code: "import", message: message, details: nil))
        }
      }
    }
  }

  private func finish(_ result: Any?) {
    let callback = reply
    job = nil
    reply = nil
    callback?(result)
  }
}

private final class ImportJob {
  private struct Entry {
    let parent: Int
    let source: URL
    let directory: Bool
    let size: Int64?
  }
  private let destination: URL
  private let fm = FileManager.default
  private let coordinator = NSFileCoordinator()
  private let cancellation = DispatchWorkItem {}
  private var entries: [Entry] = []
  private var count = 0
  private(set) var completed = 0
  private var copied: Int64 = 0
  private var total: Int64 = 0
  private var lastUpdate = 0.0
  private var send: (([String: Any]) -> Void)?

  init(destination: URL) { self.destination = destination }
  var cancelled: Bool { cancellation.isCancelled }
  func cancel() {
    cancellation.cancel()
    coordinator.cancel()
  }

  private func check() throws {
    if cancelled { throw CancellationError() }
  }

  private func report(_ name: String, scanning: Bool, force: Bool = false) {
    let now = ProcessInfo.processInfo.systemUptime
    guard force || now - lastUpdate >= 0.2 else { return }
    lastUpdate = now
    send?(["name": name, "scanning": scanning, "count": count, "completed": completed,
           "total": total, "copied": copied])
  }

  private func scan(_ source: URL, parent: Int = -1) throws {
    try check()
    let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
    // 不跟随指向授权目录之外的链接。
    guard values.isSymbolicLink != true else { return }
    let folder = values.isDirectory == true
    guard folder || values.isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme) }
    let size = values.fileSize.map { Int64($0) }
    let index = entries.count
    entries.append(Entry(parent: parent, source: source, directory: folder, size: size))
    if folder {
      let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
      for child in children { try scan(child, parent: index) }
    } else {
      count += 1
      if let size, total >= 0 { total += size } else { total = -1 }
    }
    report(source.lastPathComponent, scanning: true)
  }

  private func available(_ source: URL, in parent: URL, folder: Bool) throws -> URL {
    let name = source.lastPathComponent
    let ext = folder ? "" : source.pathExtension
    let stem = ext.isEmpty ? name : source.deletingPathExtension().lastPathComponent
    var target = parent.appendingPathComponent(name, isDirectory: folder)
    var n = 1
    while fm.fileExists(atPath: target.path) {
      try check()
      let candidate = stem + " (" + String(n) + ")" + (ext.isEmpty ? "" : "." + ext)
      target = parent.appendingPathComponent(candidate, isDirectory: folder)
      n += 1
    }
    return target
  }

  func run(_ urls: [URL], progress: @escaping ([String: Any]) -> Void) throws {
    send = progress
    // 子文件沿用所选目录的授权，直至所有异步复制结束。
    var scopes: [URL] = []
    defer {
      scopes.forEach { $0.stopAccessingSecurityScopedResource() }
      send = nil
    }
    for url in urls {
      if url.startAccessingSecurityScopedResource() { scopes.append(url) }
      try scan(url)
    }
    try check()
    try fm.createDirectory(at: destination, withIntermediateDirectories: true)
    // 文件提供方可能返回不同的路径别名，按扫描时的父目录编号还原层级。
    var directories = [-1: destination]
    report("", scanning: false, force: true)
    for (index, entry) in entries.enumerated() {
      try check()
      let source = entry.source
      guard let parent = directories[entry.parent] else { throw CocoaError(.fileNoSuchFile) }
      if entry.directory {
        let folder = try available(source, in: parent, folder: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        directories[index] = folder
      } else {
        try autoreleasepool { try copy(entry, to: parent) }
        completed += 1
      }
    }
  }

  private func copy(_ entry: Entry, to parent: URL) throws {
    let tmp = parent.appendingPathComponent(".leopard-import-" + UUID().uuidString + ".partial")
    try Data().write(to: tmp, options: .withoutOverwriting)
    defer { try? fm.removeItem(at: tmp) }
    var coordinationError: NSError?
    var failure: Error?
    coordinator.coordinate(readingItemAt: entry.source, options: [], error: &coordinationError) { url in
      do {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: tmp)
        defer { try? output.close() }
        var bytes: Int64 = 0
        while true {
          try check()
          guard let data = try input.read(upToCount: 256 * 1024), !data.isEmpty else { break }
          try output.write(contentsOf: data)
          bytes += Int64(data.count)
          copied += Int64(data.count)
          report(entry.source.lastPathComponent, scanning: false)
        }
        if let size = entry.size, size != bytes { throw CocoaError(.fileReadCorruptFile) }
        try output.synchronize()
      } catch { failure = error }
    }
    if let error = coordinationError { throw error }
    if let failure { throw failure }
    try check()
    try fm.moveItem(at: tmp, to: available(entry.source, in: parent, folder: false))
  }
}
