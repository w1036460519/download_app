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
        case "canTrash", "moveToTrash":
          guard let path = call.arguments as? String else { return reply(nil) }
          let check = call.method == "canTrash"
          DispatchQueue.global(qos: .userInitiated).async {
            let url = URL(fileURLWithPath: path)
            let manager = FileManager.default
            do {
              if check {
                // 按目标所在卷探测，不创建废纸篓，也不把权限错误当作不支持。
                _ = try manager.url(for: .trashDirectory, in: .userDomainMask,
                                    appropriateFor: url, create: false)
              } else {
                try manager.trashItem(at: url, resultingItemURL: nil)
              }
              DispatchQueue.main.async { reply(true) }
            } catch let error as NSError {
              DispatchQueue.main.async {
                if check && ((error.domain == NSPOSIXErrorDomain && error.code == Int(ENOTSUP)) ||
                             (error.domain == NSCocoaErrorDomain && error.code == NSFeatureUnsupportedError)) {
                  reply(false)
                } else {
                  reply(FlutterError(code: "trash", message: error.localizedDescription, details: error.code))
                }
              }
            }
          }
        case "openFolder", "openFile":
          let folder = call.method == "openFolder"
          guard let path = call.arguments as? String, (path as NSString).isAbsolutePath else {
            return reply(FlutterError(code: "invalid_path", message: "路径无效，请刷新列表后重试", details: nil))
          }
          let url = URL(fileURLWithPath: path, isDirectory: folder)
          do {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey])
            guard values.isDirectory == folder else {
              return reply(FlutterError(code: "wrong_type", message: "文件类型已变化，请刷新列表", details: nil))
            }
            if values.isReadable == false {
              return reply(FlutterError(code: "access_denied", message: "没有读取权限，请重新选择所在目录授权", details: nil))
            }
          } catch {
            let err = error as NSError
            let message: String
            switch (err.domain, err.code) {
            case (NSCocoaErrorDomain, NSFileReadNoSuchFileError), (NSCocoaErrorDomain, NSFileNoSuchFileError):
              message = "文件或目录不存在，请刷新列表"
            case (NSCocoaErrorDomain, NSFileReadNoPermissionError):
              message = "没有读取权限，请重新选择所在目录授权"
            default:
              message = err.localizedDescription
            }
            return reply(FlutterError(code: "path_access", message: message, details: err.code))
          }
          NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            DispatchQueue.main.async {
              if let error = error as NSError? {
                reply(FlutterError(code: "open_failed", message: error.localizedDescription, details: error.code))
              } else {
                reply(true)
              }
            }
          }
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
