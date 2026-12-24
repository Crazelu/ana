import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // About as big as a paperback, to sit beside one.
    self.setContentSize(NSSize(width: 460, height: 800))
    self.contentMinSize = NSSize(width: 340, height: 480)
    self.center()
    self.setFrameAutosaveName("Ana")

    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.backgroundColor = NSColor(named: "Paper")
    flutterViewController.backgroundColor = NSColor(named: "Paper") ?? .windowBackgroundColor

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
