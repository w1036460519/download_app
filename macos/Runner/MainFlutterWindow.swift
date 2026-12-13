import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var authorizedFolders: [URL: URL] = [:]

  private func restoreFolder(_ bookmark: Data) throws -> [String: String] {
    var stale = false
    let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                      relativeTo: nil, bookmarkDataIsStale: &stale)
    if authorizedFolders[url] == nil {
      guard url.startAccessingSecurityScopedResource() else {
        throw CocoaError(.fileReadNoPermission)
      }
      authorizedFolders[url] = url
    }
    let currentBookmark = stale
      ? try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
      : bookmark
    return ["path": url.path, "bookmark": currentBookmark.base64EncodedString()]
  }

  private func registerStorageChannel(_ controller: FlutterViewController) {
    let disk = FlutterMethodChannel(name: "leopard/disk_space", binaryMessenger: controller.engine.binaryMessenger)
    disk.setMethodCallHandler { call, reply in
      guard call.method == "availableBytes", let path = call.arguments as? String else {
        return reply(FlutterMethodNotImplemented)
      }
      // 查询实际下载目录所在卷，外接盘和默认目录的剩余空间可能不同。
      DispatchQueue.global(qos: .utility).async {
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityKey])
        DispatchQueue.main.async { reply(values?.volumeAvailableCapacity) }
      }
    }

    let channel = FlutterMethodChannel(name: "leopard/storage", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { return reply(FlutterMethodNotImplemented) }
      do {
        switch call.method {
        case "restoreFolder":
          guard let value = call.arguments as? String, let data = Data(base64Encoded: value) else {
            throw CocoaError(.fileReadCorruptFile)
          }
          reply(try self.restoreFolder(data))
        case "selectFolder":
          let panel = NSOpenPanel()
          panel.canChooseDirectories = true
          panel.canChooseFiles = false
          guard panel.runModal() == .OK, let url = panel.url else { return reply(nil) }
          let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil,
                                          relativeTo: nil)
          reply(try self.restoreFolder(data))
        default:
          reply(FlutterMethodNotImplemented)
        }
      } catch {
        reply(FlutterError(code: "folder_access", message: error.localizedDescription, details: nil))
      }
    }
  }

  deinit {
    for url in authorizedFolders.values { url.stopAccessingSecurityScopedResource() }
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true);

    // 标题栏透明 + 内容延伸到标题栏下方，使 backgroundColor 透出到标题栏
    self.titlebarAppearsTransparent = true;
    self.titleVisibility = .hidden;
    self.styleMask.insert(.fullSizeContentView);

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerStorageChannel(flutterViewController)

    super.awakeFromNib()
  }
}
