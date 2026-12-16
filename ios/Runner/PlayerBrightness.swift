import Flutter
import UIKit

/// iOS 亮度作用于整个屏幕，离开前台时先还原，返回播放页再应用。
final class PlayerBrightness: NSObject {
  private var original: CGFloat?
  private var requested: CGFloat?
  private weak var activeScreen: UIScreen?

  private var screen: UIScreen? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }?.screen
  }

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(restore), name: UIApplication.willResignActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(apply), name: UIApplication.didBecomeActiveNotification, object: nil)
    let channel = FlutterMethodChannel(name: "leopard/player_levels", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else { return reply(FlutterMethodNotImplemented) }
      switch call.method {
      case "brightness":
        reply(self.requested ?? self.screen?.brightness)
      case "setBrightness":
        guard let value = call.arguments as? NSNumber else {
          return reply(FlutterError(code: "invalid", message: "缺少亮度", details: nil))
        }
        self.requested = CGFloat(min(1, max(0, value.doubleValue)))
        self.apply()
        reply(nil)
      case "resetBrightness":
        self.requested = nil
        self.restore()
        reply(nil)
      default:
        reply(FlutterMethodNotImplemented)
      }
    }
  }

  @objc private func apply() {
    guard let requested, let screen, UIApplication.shared.applicationState == .active else { return }
    if original == nil {
      activeScreen = screen
      original = screen.brightness
    }
    screen.brightness = requested
  }

  @objc private func restore() {
    if let original { activeScreen?.brightness = original }
    original = nil
    activeScreen = nil
  }
}
