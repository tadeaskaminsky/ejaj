import Cocoa
import SwiftUI

// Renders the dashboard's Limits tab to two PNGs, <prefix>-claude.png and <prefix>-codex.png, from the cached history
// (~/Library/Application Support/EJAJ/history.json) and the Claude week peaks the app keeps in its defaults, without
// opening a window. Built and run by scripts/render-limits.sh.
@main struct RenderLimits {
  @MainActor static func main() {
    _ = NSApplication.shared
    let args = CommandLine.arguments
    let prefix = args.count > 1 ? args[1] : "build/limits"
    let width = args.count > 2 ? Double(args[2]) ?? 880 : 880
    // The app's Count from and Claude peaks live in its own defaults, not this script's.
    let app = UserDefaults(suiteName: "local.tadeas.ejaj")
    if let from = app?.string(forKey: "countFrom") { UserDefaults.standard.set(from, forKey: "countFrom") }
    let store = UsageStore()
    // "fresh" reads the agents' logs now instead of the cached history, which lags until the app's next refresh.
    for a in args.dropFirst(3) where a != "fresh" { fatalError("unknown argument \(a): use fresh") }
    if args.dropFirst(3).contains("fresh") {
      store.dataset = Collector().collect(home: FileManager.default.homeDirectoryForCurrentUser)
    }
    if let data = app?.data(forKey: "weekPeaks") {
      if let peaks = try? JSONDecoder().decode([WeekPeak].self, from: data) {
        store.weekPeakLog = peaks
      } else {
        print("warning: the app's weekPeaks don't decode, so the Claude weeks say \"not read\"")
      }
    }
    for (provider, name) in [("claude", "claude"), ("gpt", "codex")] {
      let view = LimitsView(store: store, provider: provider).padding(20).frame(width: width).background(canvas)
        .foregroundStyle(ink).environment(\.colorScheme, store.colorScheme ?? .dark)
      let renderer = ImageRenderer(content: view); renderer.scale = 2
      guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
        let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
      else { fatalError("render failed") }
      let out = "\(prefix)-\(name).png"
      try! png.write(to: URL(fileURLWithPath: out))
      print("rendered \(out) (\(store.limitWeekHistory(provider: provider)?.count ?? 0) weeks)")
    }
  }
}
