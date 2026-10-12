import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true);

    // 标题栏透明 + 内容延伸到标题栏下方，使 backgroundColor 透出到标题栏
    self.titlebarAppearsTransparent = true;
    self.titleVisibility = .hidden;
    self.styleMask.insert(.fullSizeContentView);

    // 窗口背景色与 Flutter groupedBackground（systemGroupedBackground）一致
    // Light: #F2F2F7 / Dark: #191A1C
    let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    self.backgroundColor = isDark
      ? NSColor(red: 0x19/255, green: 0x1A/255, blue: 0x1C/255, alpha: 1)
      : NSColor(red: 0xF2/255, green: 0xF2/255, blue: 0xF7/255, alpha: 1)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
