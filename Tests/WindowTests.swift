import Cocoa
import SwiftUI

// Checks that need SwiftUI and a window server, kept apart so collector-tests stays plain Foundation.
// It runs in a logged-in session (scripts/build.sh from Terminal), not over SSH.
@main struct WindowTests {
  static func main() {
    MainActor.assumeIsolated {
      _ = NSApplication.shared
      // The window the app opens. NSHostingView copies the dashboard's sizes into it, so a width cap there would stop
      // a title-bar double-click short of the screen. The minimum proves the sizes reached the window at all, and on
      // glass the frost between them must not stop that.
      let window = dashboardWindow(UsageStore())
      let host = glassy ? window.contentView!.subviews[0] : window.contentView!
      window.setContentSize(NSSize(width: 100, height: 100)); window.layoutIfNeeded()
      let room = NSSize(width: host.frame.width, height: host.frame.height - host.safeAreaInsets.top)
      precondition(room.width >= 880 && room.height >= 560, "dashboard squeezed to \(room) below the title bar")
      window.zoom(nil); window.layoutIfNeeded()
      let screen = (window.screen ?? NSScreen.main!).visibleFrame
      precondition(window.frame.size == screen.size, "zoom stops at \(window.frame.size) of \(screen.size)")
    }
    // The quick view's panel fits both its figures and its help card, which takes their place, and measuring it leaves
    // the help as it was.
    let quickStore = UsageStore()
    let figures = NSHostingView(rootView: QuickView(store: quickStore, open: {}, quit: {})).fittingSize.height
    quickStore.quickHelp = true
    let help = NSHostingView(rootView: QuickView(store: quickStore, open: {}, quit: {})).fittingSize.height
    let height = quickViewHeight(quickStore)
    precondition(figures > 0 && height >= figures && height >= help, "quick view \(height) for \(figures) / \(help)")
    precondition(quickStore.quickHelp, "measuring the quick view closed its help")
    quickStore.quickHelp = false; _ = quickViewHeight(quickStore)
    precondition(!quickStore.quickHelp, "measuring the quick view opened its help")
    // Every tab has a help card, and so does the quick view.
    precondition(Dashboard.tabs.allSatisfy { helpTopics[$0.value] != nil } && helpTopics["quick"] != nil)
    print("PASS: dashboard window fills the screen and keeps its minimum; quick view fits its help; every tab has help")
  }
}
