import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // 隐藏标题栏，Flutter 内容延伸到标题栏区域
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.styleMask.insert(.fullSizeContentView)

    // 窗口背景色与 Flutter 启动加载页一致，消除首帧前黑屏
    let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    self.backgroundColor = isDark
      ? NSColor(red: 0x1C/255, green: 0x1B/255, blue: 0x1F/255, alpha: 1)
      : NSColor(red: 0xFF/255, green: 0xFB/255, blue: 0xFE/255, alpha: 1)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
