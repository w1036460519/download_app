import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var playerBrightness: PlayerBrightness?
  private var fileImport: FileImport?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    playerBrightness = PlayerBrightness(messenger: engineBridge.applicationRegistrar.messenger())
    fileImport = FileImport(messenger: engineBridge.applicationRegistrar.messenger())
    let channel = FlutterMethodChannel(
      name: "leopard/disk_space",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, reply in
      guard call.method == "availableBytes" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      guard let path = call.arguments as? String else {
        reply(nil)
        return
      }
      let attributes = try? FileManager.default.attributesOfFileSystem(forPath: path)
      reply(attributes?[.systemFreeSize] as? NSNumber)
    }
  }
}
