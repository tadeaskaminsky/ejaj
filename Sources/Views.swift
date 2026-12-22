import SwiftUI
import Charts
import AppKit
import ServiceManagement
import UserNotifications

// Use the property wrapper with the command-line SDK.
typealias ViewState<Value> = SwiftUI.State<Value>

func adaptive(_ light: (Double, Double, Double), _ dark: (Double, Double, Double)) -> Color {
  Color(
    nsColor: NSColor(
      name: nil,
      dynamicProvider: { appearance in
        let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
      }))
}
let ink = adaptive((0.15, 0.18, 0.23), (0.91, 0.93, 0.96))
let muted = adaptive((0.51, 0.55, 0.61), (0.59, 0.64, 0.71))
let blue = Color(red: 0.38, green: 0.68, blue: 0.94)
let orange = Color(red: 0.88, green: 0.53, blue: 0.31)
let canvas = adaptive((0.96, 0.97, 0.985), (0.065, 0.075, 0.095))
let surface = adaptive((1, 1, 1), (0.105, 0.12, 0.145))
// The selected pill in a picker and pressed chips: one step above the panel.
let raised = adaptive((1, 1, 1), (0.21, 0.23, 0.275))
// Liquid Glass from macOS 26 on. The dashboard window and the quick view sit on a frosted behind-window blur
// (`glassed`) under a veil of the canvas colour (`backdrop`), and cards and controls float on it as glass. Older
// systems keep the solid colours.
let glassy: Bool = { if #available(macOS 26, *) { return true } else { return false } }()
// What sits behind a whole window or the quick view: a veil of the canvas colour over the frost, which on its own
// looked too pale, and the solid canvas colour without glass. Apply it once per window, since two veils stack.
var backdrop: Color { glassy ? canvas.opacity(0.45) : canvas }
extension View {
  // A card. On macOS 26 a see-through surface over the window's frost with a light rim along its top edge, which reads
  // as glass. Real Liquid Glass on every card samples what is under it on each frame, and a tab full of cards no longer
  // kept up with a 120 Hz display; glass stays on the few controls (controlGlass). Before macOS 26 the solid surface
  // with a hairline edge.
  @ViewBuilder func card(_ radius: CGFloat) -> some View {
    if glassy {
      let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
      background(surface.opacity(0.55), in: shape).overlay(
        shape.strokeBorder(
          LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
    } else {
      background(surface, in: RoundedRectangle(cornerRadius: radius)).overlay(
        RoundedRectangle(cornerRadius: radius).strokeBorder(ink.opacity(0.06)))
    }
  }
  // A control's track or face: interactive glass on macOS 26, which lights up under the pointer and when pressed by
  // itself. Before that the given fill with a hairline edge.
  @ViewBuilder func controlGlass<S: InsettableShape>(_ shape: S, fill: Color, edge: Double = 0.06) -> some View {
    if #available(macOS 26, *) {
      glassEffect(.regular.interactive(), in: shape)
    } else {
      background(shape.fill(fill)).overlay(shape.strokeBorder(ink.opacity(edge)))
    }
  }
  // A row of glass controls rendered together, which macOS 26 draws in one pass rather than one per control. Not around
  // a Menu: inside the container its label (the gear) is left blank.
  @ViewBuilder func glassGroup() -> some View {
    if #available(macOS 26, *) { GlassEffectContainer { self } } else { self }
  }
}
// On macOS 26 a whole window or the quick view sits on a frosted behind-window blur with the given corner radius.
// Before that the view is returned as it is. A blur, because Liquid Glass as the backdrop either looked like a solid
// fill over a dark desktop (regular) or left the text behind the window sharp (clear). The blur stays on while EJAJ
// is in the background, since the quick view never activates it and a flat dashboard behind other apps lost the
// look. The view is pinned with constraints, so its sizes still reach the window.
func glassed(_ view: NSView, radius: CGFloat) -> NSView {
  guard #available(macOS 26, *) else { return view }
  let frost = NSVisualEffectView()
  frost.material = .underWindowBackground; frost.blendingMode = .behindWindow
  frost.state = .active
  frost.maskImage = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
    NSColor.black.setFill(); NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill(); return true
  }
  frost.maskImage?.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
  frost.maskImage?.resizingMode = .stretch
  view.translatesAutoresizingMaskIntoConstraints = false; frost.addSubview(view)
  NSLayoutConstraint.activate([
    view.leadingAnchor.constraint(equalTo: frost.leadingAnchor),
    view.trailingAnchor.constraint(equalTo: frost.trailingAnchor),
    view.topAnchor.constraint(equalTo: frost.topAnchor), view.bottomAnchor.constraint(equalTo: frost.bottomAnchor),
  ])
  return frost
}
// The dashboard's window. On glass it is see-through and the frost runs under the title bar too.
@MainActor func dashboardWindow(_ store: UsageStore) -> NSWindow {
  let w = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
  w.title = "EJAJ"; w.titlebarAppearsTransparent = true; w.backgroundColor = NSColor.windowBackgroundColor
  if glassy { w.isOpaque = false; w.backgroundColor = .clear; w.styleMask.insert(.fullSizeContentView) }
  let host = NSHostingView(rootView: Dashboard(store: store).environment(\.locale, Locale(identifier: "en_US")))
  w.contentView = glassed(host, radius: 16)
  w.minSize = NSSize(width: 880, height: 560); w.isReleasedWhenClosed = false
  return w
}
// The dashboard's motion: a short spring for things that move, and only quick fades with Reduce Motion on.
func motion(_ reduce: Bool) -> Animation { reduce ? .easeOut(duration: 0.15) : .snappy(duration: 0.32) }
// A tab's content coming in rises a little as it fades in. The old content goes at once: fading it out kept both tabs
// on screen and drawn for the whole animation.
func arrival(_ reduce: Bool) -> AnyTransition {
  reduce ? .asymmetric(insertion: .opacity, removal: .identity)
    : .asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .identity)
}
// A figure rolls to its new value.
func rolling(_ reduce: Bool) -> ContentTransition { reduce ? .opacity : .numericText() }
// A help card unfolds from its top edge.
func unfold(_ reduce: Bool) -> AnyTransition {
  reduce ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
}
func providerColor(_ p: String) -> Color { p == "gpt" ? blue : orange }
func providerName(_ p: String) -> String { p == "gpt" ? "Codex" : "Claude" }

// macOS notifications: a new daily record, the Claude week running low, a new EJAJ. What was sent is remembered in
// UserDefaults so nothing repeats after a restart. Only an .app bundle can post them, so a bare binary (tests,
// renders) skips them.
@MainActor final class Notifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Notifier()
  var open: (() -> Void)?
  private var log: NoticeLog =
    UserDefaults.standard.data(forKey: "noticeLog").flatMap { try? JSONDecoder().decode(NoticeLog.self, from: $0) }
    ?? NoticeLog()
  var sent: NoticeLog { log }
  private var available: Bool { Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil }
  func start() {
    guard available else { return }
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
  }
  // Logged as sent only once macOS has taken it, so a notice that couldn't be shown (no permission yet, or turned off
  // in System Settings) comes again at the next check.
  func send(_ notice: Notice?) {
    guard let notice, available, !pending.contains(notice.title) else { return }
    pending.insert(notice.title)
    let content = UNMutableNotificationContent()
    content.title = notice.title; content.body = notice.body; content.sound = .default
    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      let allowed = [.authorized, .provisional].contains(settings.authorizationStatus)
      guard allowed else { Task { @MainActor in Notifier.shared.pending.remove(notice.title) }; return }
      center.add(request) { error in
        Task { @MainActor in
          let notifier = Notifier.shared
          notifier.pending.remove(notice.title)
          guard error == nil else { return }
          notifier.log = noted(notice, in: notifier.log)
          if let data = try? JSONEncoder().encode(notifier.log) { UserDefaults.standard.set(data, forKey: "noticeLog") }
        }
      }
    }
  }
  private var pending = Set<String>()
  // Shown even while EJAJ is in front; a click opens the dashboard.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) { completionHandler([.banner, .sound]) }
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    Task { @MainActor in Notifier.shared.open?() }
    completionHandler()
  }
}
private let slovakClock: DateFormatter = {
  let f = DateFormatter(); f.dateFormat = "HH:mm"; f.locale = Locale(identifier: "sk_SK")
  f.timeZone = dayFormatter.timeZone; return f
}()
private let slovakTime: DateFormatter = {
  let f = DateFormatter(); f.dateFormat = "EEE HH:mm"; f.locale = Locale(identifier: "sk_SK")
  f.timeZone = dayFormatter.timeZone; return f
}()
@MainActor final class UsageStore: ObservableObject {
  // Notifications on or off, from the gear menu.
  @Published var notifications = UserDefaults.standard.object(forKey: "notifications") as? Bool ?? true {
    didSet { UserDefaults.standard.set(notifications, forKey: "notifications") }
  }
  func notify(_ notice: Notice?) { if notifications { Notifier.shared.send(notice) } }
  // Checks the rules after new data: today's record and the Claude week.
  func checkNotices() {
    var byDay: [String: Double] = [:]
    for r in countedRows { byDay[r.date, default: 0] += r.knownCost }
    notify(
      recordNotice(
        costByDay: byDay, today: dayFormatter.string(from: Date()), log: Notifier.shared.sent, money: money))
    if let week = plan?.weekly, let reset = week.resetsAt {
      let minute = { (d: Date) in slovakTime.string(from: Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 60).rounded() * 60)) }
      notify(
        weekNotice(
          used: week.used, resetsAt: reset, now: Date(), log: Notifier.shared.sent,
          runsOut: limitForecasts().week?.runsOut, time: minute))
    }
    let clock = { (d: Date) in slovakClock.string(from: Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 60).rounded() * 60)) }
    notify(fiveHourNotice(limitForecasts().five, now: Date(), log: Notifier.shared.sent, time: clock))
  }
  @Published var theme = UserDefaults.standard.string(forKey: "appearance") ?? "dark" {
    didSet { UserDefaults.standard.set(theme, forKey: "appearance"); applyTheme() }
  }
  var colorScheme: ColorScheme? { theme == "system" ? nil : (theme == "dark" ? .dark : .light) }
  func applyTheme() {
    NSApp.appearance = theme == "system" ? nil : NSAppearance(named: theme == "dark" ? .darkAqua : .aqua)
  }
  // The Christmas edition: "auto" in season (christmasSeason), or "on" / "off".
  @Published var christmas = UserDefaults.standard.string(forKey: "christmas").flatMap {
    ["auto", "on", "off"].contains($0) ? $0 : nil
  } ?? "auto" {
    didSet { UserDefaults.standard.set(christmas, forKey: "christmas") }
  }
  var festive: Bool { christmas == "on" || (christmas == "auto" && christmasSeason(Date())) }
  @Published var currency = UserDefaults.standard.string(forKey: "currency") == "USD" ? "USD" : "EUR" {
    didSet { UserDefaults.standard.set(currency, forKey: "currency"); onChange?() }
  }
  // Extra folders with Claude session logs, from the gear menu: for apps that run Claude with their own config
  // folder instead of ~/.claude. A change rescans right away.
  @Published var sessionFolders = UserDefaults.standard.stringArray(forKey: "sessionFolders") ?? [] {
    didSet { UserDefaults.standard.set(sessionFolders, forKey: "sessionFolders"); rescan() }
  }
  // Adds a typed, picked or found session folder. Returns why it can't be added, or nil once it is.
  func addSessionFolder(_ typed: String) -> String? {
    let path = normalizedFolder(typed)
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    if let problem = sessionFolderProblem(path, home: home, added: sessionFolders) { return problem }
    sessionFolders.append(path); return nil
  }
  // The folder picker, for the Choose… button. Config folders such as ~/.claude are hidden, so hidden files show.
  static func chooseFolder() -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
    panel.showsHiddenFiles = true
    panel.message =
      "Choose the folder where the app keeps its Claude sessions (the one with projects inside, or projects itself)."
    panel.prompt = "Add"
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    return url.standardizedFileURL.path
  }
  // The log folders EJAJ reads already, built in and added, which the sheet's search leaves out.
  var readFolders: Set<String> {
    Set(collector.roots(home: FileManager.default.homeDirectoryForCurrentUser, claudeFolders: sessionFolders).claude
      .map(\.path))
  }
  static func tilde(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
  // What the last scan found in an added session folder, for the gear menu. nil before the first scan with it.
  func folderStatus(_ path: String) -> String? {
    guard let logs = dataset?.folderLogs else { return nil }
    guard let count = logs[path] else { return "folder not found" }
    return count == 0 ? "no Claude logs" : "\(count) log\(count == 1 ? "" : "s")"
  }
  // A refresh that is already scanning would miss the change, so it scans once more when it ends.
  private var rescanPending = false
  private func rescan() { refresh(byUser: true) }
  // Registered with launchd through SMAppService; macOS lists it under Login Items.
  @Published var launchAtLogin = SMAppService.mainApp.status == .enabled {
    didSet {
      guard launchAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
      do {
        if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      } catch { self.error = "Launch at login: \(error.localizedDescription)"; launchAtLogin = !launchAtLogin }
    }
  }
  // Opens pricing.json in the default editor, seeding it with the bundled prices on first use.
  func editPricing() {
    let url = Pricing.fileURL
    if !FileManager.default.fileExists(atPath: url.path) { try? Pricing.seedJSON().write(to: url, options: .atomic) }
    NSWorkspace.shared.open(url)
  }
  @Published var exchangeRate: ExchangeRate = {
    if let data = UserDefaults.standard.data(forKey: "exchangeRate"),
      let rate = try? JSONDecoder().decode(ExchangeRate.self, from: data), rate.usdPerEUR.isFinite, rate.usdPerEUR > 0
    {
      return rate
    }
    return .bundled
  }()
  private var lastExchangeAttempt = Date.distantPast
  func money(_ usd: Double) -> String { currencyAmount(exchangeRate.convert(usd, currency: currency), currency) }
  // Price lists and other tools count in dollars, so euros come with the USD figure next to them.
  func moneyWithUSD(_ usd: Double) -> String {
    currency == "EUR" ? money(usd) + " (" + currencyAmount(usd, "USD") + ")" : money(usd)
  }
  // The line under a big euro figure: the USD amount and the ECB rate it was converted at.
  func usdLine(_ usd: Double) -> String? {
    currency == "EUR" ? usdNote(usd, rate: exchangeRate) : nil
  }
  func refreshExchange() {
    guard Date().timeIntervalSince(lastExchangeAttempt) > 21600 else { return }; lastExchangeAttempt = Date()
    Task {
      do {
        let request = URLRequest(
          url: URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!, timeoutInterval: 15)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 1_000_000,
          let rate = ExchangeRate.parse(data)
        else { return }
        if rate.date >= exchangeRate.date {
          exchangeRate = rate;
          if let encoded = try? JSONEncoder().encode(rate) {
            UserDefaults.standard.set(encoded, forKey: "exchangeRate")
          }
        }
        onChange?()
      } catch {}
    }
  }
  // A newer EJAJ on GitHub, checked at launch and every 6 hours, or from the gear menu. The offer and the status
  // line are kept apart, so an offer survives a failed install or a check that couldn't reach GitHub.
  enum UpdateStatus: Equatable { case idle, checking, upToDate, installing, failed(String) }
  @Published var updateOffer: ReleaseInfo?
  @Published var updateStatus = UpdateStatus.idle
  private var lastUpdateSuccess = Date.distantPast, lastUpdateAttempt = Date.distantPast
  func checkForUpdate(force: Bool = false) {
    guard updateStatus != .checking, updateStatus != .installing else { return }
    let now = Date()
    // A check that worked holds for 6 hours. One that didn't (offline at login, say) is tried again in 15 minutes.
    guard force || (now.timeIntervalSince(lastUpdateSuccess) > 21600 && now.timeIntervalSince(lastUpdateAttempt) > 900)
    else { return }
    lastUpdateAttempt = now
    if force { updateStatus = .checking }
    Task {
      switch await Updater.check() {
      case .success(let release):
        lastUpdateSuccess = Date(); updateOffer = release
        if let release { notify(updateNotice(version: release.version, log: Notifier.shared.sent)) }
        updateStatus = force && release == nil ? .upToDate : .idle
      case .failure(let e):
        // Background failures stay quiet; only an asked-for check says what went wrong.
        if force { updateStatus = .failed(e.message) }
      }
    }
  }
  // Downloads and checks the update, then quits; the new version opens by itself.
  func installUpdate() {
    guard let release = updateOffer else { return }
    updateStatus = .installing
    Task {
      do {
        try await Updater.install(release)
        NSApp.terminate(nil)
      } catch {
        updateStatus = .failed(
          ((error as? UpdateError)?.message ?? error.localizedDescription) + ". The Update button tries again.")
      }
    }
  }
  // Claude plan limits (5-hour and weekly), read every 5 minutes. A failed read keeps the last numbers.
  @Published var plan: PlanLimits?
  @Published var planState = PlanState.loading
  // Readings of the plan limits over the last 7 days, for the forecasts and the capacity estimate. Kept across
  // launches.
  @Published var planSamples: [PlanSample] =
    UserDefaults.standard.data(forKey: "planSamples").flatMap { try? JSONDecoder().decode([PlanSample].self, from: $0) }
    ?? []
  {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(planSamples), forKey: "planSamples") }
  }
  // The highest weekly percentage of each weekly window, kept for good for the Limits tab. A first run fills it from
  // the 7 days of readings.
  // Peaks that don't decode are set aside under weekPeaks.unreadable before the next read overwrites them.
  @Published var weekPeakLog: [WeekPeak] = {
    let defaults = UserDefaults.standard, data = defaults.data(forKey: "weekPeaks")
    let saved = data.flatMap { try? JSONDecoder().decode([WeekPeak].self, from: $0) }
    if let data, saved == nil, defaults.data(forKey: "weekPeaks.unreadable") == nil {
      defaults.set(data, forKey: "weekPeaks.unreadable")
    }
    let samples =
      defaults.data(forKey: "planSamples").flatMap { try? JSONDecoder().decode([PlanSample].self, from: $0) } ?? []
    return weekPeaks(from: samples, into: saved ?? [])
  }()
  {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(weekPeakLog), forKey: "weekPeaks") }
  }
  // Every weekly window back to the first usage of the provider (claude or gpt), newest first. nil until EJAJ has
  // read a weekly reset once: from the Claude plan, or for Codex from the rate limits in the Codex logs.
  func limitWeekHistory(provider: String = "claude") -> [LimitWeek]? {
    let hourly = counted(dataset?.hourly ?? [], from: countFrom)
    if provider == "gpt" {
      let peaks = dataset?.codexWeekPeaks ?? []
      return peaks.isEmpty ? nil : codexLimitWeeks(hourly: hourly, peaks: peaks, now: Date())
    }
    guard let reset = plan?.weekly?.resetsAt ?? weekPeakLog.last?.reset else { return nil }
    return limitWeeks(hourly: hourly, reset: reset, peaks: weekPeakLog, now: Date())
  }
  // When the 5-hour and weekly limits run out at the current pace. Measured at the last read, not at the clock, so
  // the time doesn't creep later between reads while `used` stands still.
  func limitForecasts() -> (five: LimitForecast?, week: LimitForecast?) {
    let now = planFetched ?? Date()
    return (
      plan?.fiveHour.flatMap { fiveHourForecast($0, samples: planSamples, now: now) },
      plan?.weekly.flatMap { weeklyForecast($0, samples: planSamples, now: now) }
    )
  }
  // How many Claude Code tokens a whole session and a whole week hold, from the readings of the last 7 days.
  func limitCapacities() -> (five: LimitCapacity?, week: LimitCapacity?) {
    guard let data = dataset, let hourly = data.hourly, let through = isoDate(data.updatedAt) else { return (nil, nil) }
    // A day more than the readings go back, so the first day's hours are all there.
    let from = dayFormatter.string(from: through.addingTimeInterval(-691_200))
    let recent = hourly.filter { $0.date >= from }
    return (
      limitCapacity(planSamples, .fiveHour, hourly: recent, through: through, minPoints: 20),
      limitCapacity(planSamples, .weekly, hourly: recent, through: through, minPoints: 5)
    )
  }
  // The quick view's help card, shown in place of its figures.
  @Published var quickHelp = false
  @Published var planFetched: Date?
  private var lastPlanAttempt = Date.distantPast
  private var planBusy = false
  func refreshPlan(force: Bool = false) {
    guard !planBusy, force || Date().timeIntervalSince(lastPlanAttempt) >= 300 else { return }
    planBusy = true; lastPlanAttempt = Date()
    Task.detached(priority: .utility) {
      let result = await ClaudePlan.fetch()
      await MainActor.run { [weak self] in
        guard let self else { return }; self.planBusy = false
        switch result {
        case .success(let limits):
          self.plan = limits; self.planState = .ok; self.planFetched = Date()
          self.planSamples = addPlanSample(self.planSamples, limits, at: Date()); self.checkNotices()
          if let w = limits.weekly, let reset = w.resetsAt {
            self.weekPeakLog = addWeekPeak(self.weekPeakLog, used: w.used, reset: reset)
          }
        case .failure(let state):
          self.planState = state
          // A network or server error keeps the last numbers; a lost login or a non-subscription account clears them.
          if case .failed = state {} else { self.plan = nil; self.planFetched = nil }
        }
      }
    }
  }
  // Opens Terminal on Claude Code's sign-in. EJAJ reads the limits again when you come back to it.
  func signInToClaude() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ejaj-claude-login.command")
    do {
      try claudeLoginScript().write(to: url, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
      NSWorkspace.shared.open(url)
    } catch { self.error = "Could not start the Claude sign-in: \(error.localizedDescription)" }
  }
  @Published var dataset: Dataset?
  @Published var busy = false
  // Only a refresh the user asked for turns the Refresh icon. Turning it on every 30-second read redrew the whole
  // dashboard at display rate for as long as the read took.
  @Published var spinning = false
  // The last range is remembered between launches.
  @Published var days =
    [1, 7, 30, 90, 0].contains(UserDefaults.standard.integer(forKey: "range"))
      && UserDefaults.standard.object(forKey: "range") != nil ? UserDefaults.standard.integer(forKey: "range") : 30
  {
    didSet { UserDefaults.standard.set(days, forKey: "range") }
  }
  @Published var provider = "all"
  @Published var error: String?
  @Published var lastRefresh: Date?
  @Published var archiving = false
  @Published var archiveResult: (text: String, failed: Bool)?
  var timer: Timer?
  var onChange: (() -> Void)?
  let collector = Collector()
  let collectionQueue = DispatchQueue(label: "local.tadeas.ejaj.collection", qos: .utility)
  let cacheURL: URL
  init() {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("EJAJ", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    cacheURL = dir.appendingPathComponent("history.json")
    Pricing.load()
    applyTheme()
    if let d = try? Data(contentsOf: cacheURL), let value = try? JSONDecoder().decode(Dataset.self, from: d) {
      dataset = value
    }
    if let note = Updater.takeFailureNote() { updateStatus = .failed(note) }
  }
  func start() {
    refresh();
    timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refresh() }
    }
  }
  func refresh(byUser: Bool = false) {
    if byUser { spinning = true; if busy { rescanPending = true } }
    refreshExchange(); refreshPlan(); checkForUpdate()
    guard !busy else { return }; busy = true; error = nil
    Pricing.load()
    let collector = self.collector, folders = sessionFolders
    collectionQueue.async { [weak self] in
      let scans = collector.scans, value = collector.collect(claudeFolders: folders)
      let rescanned = collector.scans != scans
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }; self.busy = false
        // A refresh asked for during this read runs after it, and the icon turns until that one ends.
        if !self.rescanPending { self.spinning = false }
        // A session folder that gives nothing would look the same as one that works, so it is named.
        if let empty = folders.first(where: { (value.folderLogs?[$0] ?? 0) == 0 }) {
          self.error = value.folderLogs?[empty] == nil
            ? "Session folder \(Self.tilde(empty)) doesn't exist (any more)."
            : "Session folder \(Self.tilde(empty)) has no Claude session logs."
        }
        if value.unreadable > 0 { self.error = "Some local files could not be read (\(value.unreadable))." }
        if let e = Pricing.fileError { self.error = e }
        let decision = refreshDecision(current: self.dataset, incoming: value)
        if (!value.rows.isEmpty || self.dataset == nil) && decision.adopt {
          // Unchanged logs give the saved history back with only a new read time, not worth rewriting the file
          // unless a session folder was added or removed, which changes the folder counts.
          let changed = rescanned || value.folderLogs != self.dataset?.folderLogs
            || self.dataset?.unreadable != value.unreadable
          self.dataset = value;
          if changed && decision.persist, let json = try? JSONEncoder().encode(value) {
            try? json.write(to: self.cacheURL, options: .atomic)
          }
        } else if value.rows.isEmpty && self.dataset != nil && value.unreadable == 0 {
          self.error = "No local usage logs found. Showing the last saved history."
        }
        self.lastRefresh = Date(); self.onChange?(); self.checkNotices()
        if self.rescanPending { self.rescanPending = false; self.refresh() }
      }
    }
  }
  var rows: [UsageRow] { filtered(days: days, provider: provider) }
  // Count from in the gear menu: days before it are left out everywhere. nil counts every record.
  // A hand-edited value that isn't a real yyyy-MM-dd day would hide every row, so it counts as unset.
  @Published var countFrom = UserDefaults.standard.string(forKey: "countFrom").flatMap {
    dayFormatter.date(from: $0).map(dayFormatter.string) == $0 ? $0 : nil
  } {
    didSet { UserDefaults.standard.set(countFrom, forKey: "countFrom"); onChange?() }
  }
  var countedRows: [UsageRow] { counted(dataset?.rows ?? [], from: countFrom) }
  func filtered(days: Int, provider: String = "all") -> [UsageRow] {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Bratislava")!
    let start = dayFormatter.string(from: cal.date(byAdding: .day, value: 1 - days, to: Date())!);
    let end = dayFormatter.string(from: Date())
    return countedRows.filter {
      (days == 0 || $0.date >= start) && $0.date <= end && (provider == "all" || $0.provider == provider)
    }
  }
  func hourlyRows(on date: String, provider: String = "all") -> [UsageRow] {
    counted(dataset?.hourly ?? [], from: countFrom).filter {
      $0.date == date && (provider == "all" || $0.provider == provider)
    }
  }
  func hourlyToday(provider: String = "all") -> [UsageRow] {
    hourlyRows(on: dayFormatter.string(from: Date()), provider: provider)
  }
  // Project names given in the Projects tab, keyed by the name EJAJ found.
  @Published var projectNames = UserDefaults.standard.dictionary(forKey: "projectNames") as? [String: String] ?? [:] {
    didSet { UserDefaults.standard.set(projectNames, forKey: "projectNames") }
  }
  // Renames a project (see projectRename in Models.swift). Returns the name it now has.
  @discardableResult func renameProject(_ p: ProjectTotal, to name: String) -> String {
    let result = projectRename(projectNames, name: p.name, originals: p.originals, to: name)
    projectNames = result.names; return result.name
  }
  // The sessions with the project names given in the Projects tab. nil before the first scan that read them.
  var sessions: [SessionUsage]? { dataset?.sessions.map { renamingProjects($0, projectNames) } }
  // The sessions' usage in the chosen range and platform, after Count from. nil before the first scan that read them.
  func sessionTotals() -> [SessionTotal]? {
    guard let sessions else { return nil }
    return totalsBySession(sessions, from: rangeStart, through: dayFormatter.string(from: Date()), provider: provider)
  }
  // The first day the range counts, after Count from. nil counts every day.
  var rangeStart: String? {
    let start = days == 0 ? nil : dayFormatter.string(from: bratislava.date(byAdding: .day, value: 1 - days, to: Date())!)
    return [start, countFrom].compactMap { $0 }.max()
  }
  // Today's part of every session on the chosen platform, whatever the range, for Running now.
  func todayTotals() -> [SessionTotal] {
    let today = dayFormatter.string(from: Date())
    return totalsBySession(sessions ?? [], from: today, through: today, provider: provider)
  }
  // The hourly rows of the chosen range and platform, for the Patterns tab.
  func hourlyInRange() -> [UsageRow] {
    let from = rangeStart ?? "", today = dayFormatter.string(from: Date())
    return (dataset?.hourly ?? []).filter {
      $0.date >= from && $0.date <= today && (provider == "all" || $0.provider == provider)
    }
  }
  func allRows(provider: String = "all") -> [UsageRow] {
    countedRows.filter { provider == "all" || $0.provider == provider }
  }
  func total(_ rows: [UsageRow]) -> Int { rows.reduce(0) { $0 + $1.tokens } }
  func cost(_ rows: [UsageRow]) -> Double { rows.reduce(0) { $0 + $1.knownCost } }
  // Runs ~/projects/token-archive/archive.py, which counts, commits (GPG-signed) and pushes.
  // Apps start with a bare PATH, so Homebrew comes first: its python3 reads .zst and git needs its gpg.
  func archive() {
    guard !archiving else { return }; archiving = true; archiveResult = nil
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let script = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        "projects/token-archive/archive.py"
      ).path
      let result: (String, Bool)
      if !FileManager.default.fileExists(atPath: script) {
        result = ("Not found: ~/projects/token-archive/archive.py", true)
      } else {
        let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env");
        p.arguments = ["python3", script]
        var env = ProcessInfo.processInfo.environment;
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin");
        p.environment = env
        p.standardOutput = pipe; p.standardError = pipe
        do {
          try p.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
          let output = String(decoding: data, as: UTF8.self)
          let total =
            output.range(of: "archive [0-9,]+", options: .regularExpression).map { output[$0].dropFirst(8) } ?? ""
          let last =
            output.split(separator: "\n").last.map(String.init) ?? "archive.py exited with \(p.terminationStatus)"
          result = p.terminationStatus == 0 ? ("Archived and pushed: \(total) tokens", false) : (last, true)
        } catch { result = (error.localizedDescription, true) }
      }
      DispatchQueue.main.async { [weak self] in
        self?.archiving = false; self?.archiveResult = result
      }
    }
  }
}
// A row of choices in a capsule track; the chosen one sits on a raised pill that slides between them. Drawn in
// SwiftUI rather than AppKit's segmented control, so it matches the panels and shows up in renders.
struct PillPicker<Value: Hashable>: View {
  @Binding var selection: Value
  var options: [(value: Value, label: String, dot: Color?)]
  var size: CGFloat = 14
  @Namespace private var pill
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    HStack(spacing: 2) {
      ForEach(Array(options.enumerated()), id: \.offset) { _, option in
        let on = selection == option.value
        Button {
          withAnimation(motion(reduceMotion)) { selection = option.value }
        } label: {
          HStack(spacing: 6) {
            if let dot = option.dot { Dot(color: dot) }
            Text(option.label)
          }.font(.system(size: size, weight: on ? .semibold : .medium)).foregroundStyle(on ? ink : muted)
            .padding(.horizontal, size * 0.95).frame(height: size * 2.2)
            .background {
              // The pill slides to its new place, or with Reduce Motion fades out here and in there.
              if on {
                let face = Capsule().fill(raised).shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
                if reduceMotion { face.transition(.opacity) } else { face.matchedGeometryEffect(id: "pill", in: pill) }
              }
            }
            .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
      }
    }.padding(3).controlGlass(Capsule(), fill: ink.opacity(0.055))
  }
}
// Toolbar buttons: a soft rounded square that lights up under the pointer and darkens while pressed.
struct ChipStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Chip(pressed: configuration.isPressed) { configuration.label } }
}
struct Chip<Label: View>: View {
  var pressed = false
  @ViewBuilder var label: Label
  @Environment(\.isEnabled) private var enabled
  @ViewState private var hovered = false
  var body: some View {
    label.font(.system(size: 12, weight: .medium)).foregroundStyle(enabled ? ink : muted)
      .padding(.horizontal, 9).frame(minWidth: 30, minHeight: 30)
      .controlGlass(
        RoundedRectangle(cornerRadius: 9, style: .continuous),
        fill: pressed ? raised : ink.opacity(hovered && enabled ? 0.1 : 0.055), edge: 0.07)
      .contentShape(RoundedRectangle(cornerRadius: 9)).onHover { hovered = $0 }
  }
}
// Shown in the header when GitHub has a newer EJAJ. A click shows what changed and installs it.
struct UpdateChip: View {
  @ObservedObject var store: UsageStore
  var release: ReleaseInfo
  @ViewState private var open = false
  var body: some View {
    Button {
      open = true
    } label: {
      Label("Update", systemImage: "arrow.down.circle.fill").foregroundStyle(blue)
    }.buttonStyle(ChipStyle()).help("EJAJ \(release.version) is on GitHub")
      .popover(isPresented: $open, arrowEdge: .bottom) {
        VStack(alignment: .leading, spacing: 12) {
          Text("EJAJ \(release.version)").font(.system(size: 15, weight: .semibold))
          Text("You have \(Updater.currentVersion). Installing quits EJAJ, replaces it and opens the new version.")
            .font(.system(size: 12)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
          if !release.notes.isEmpty {
            ScrollView {
              Text(
                (try? AttributedString(
                  markdown: release.notes,
                  options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(release.notes)
              ).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }.frame(maxHeight: 220)
          }
          HStack {
            if let page = release.page { Link("View on GitHub", destination: page).font(.system(size: 12)) }
            Spacer()
            Button("Later") { open = false }
            Button("Install and restart") { open = false; store.installUpdate() }.keyboardShortcut(.defaultAction)
          }
        }.padding(16).frame(width: 380)
      }
  }
}
// Next to the tab picker while the Claude limits can't be read: says why and offers the sign-in or a retry.
struct PlanChip: View {
  @ObservedObject var store: UsageStore
  var notice: PlanNotice
  @ViewState private var open = false
  var body: some View {
    Button {
      open = true
    } label: {
      Label(notice.title, systemImage: "exclamationmark.triangle.fill").foregroundStyle(orange)
    }.buttonStyle(ChipStyle()).help(notice.detail)
      .popover(isPresented: $open, arrowEdge: .bottom) {
        VStack(alignment: .leading, spacing: 12) {
          Text("Claude limits are not showing").font(.system(size: 15, weight: .semibold))
          Text(notice.detail).font(.system(size: 12)).foregroundStyle(muted)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          HStack {
            Button("Try again") { open = false; store.refreshPlan(force: true) }
            Spacer()
            if notice.signIn {
              Button("Sign in") { open = false; store.signInToClaude() }.keyboardShortcut(.defaultAction)
            }
          }
        }.padding(16).frame(width: 340)
      }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        store.refreshPlan(force: true)
      }
  }
}
// Christmas colours: the bulbs of the garland and the hat. Provider colours stay as they are.
enum Xmas {
  static let red = Color(red: 0.90, green: 0.22, blue: 0.24)
  static let gold = Color(red: 1.0, green: 0.78, blue: 0.30)
  static let green = Color(red: 0.24, green: 0.74, blue: 0.40)
  static let bulbs = [red, gold, green, Color(red: 0.40, green: 0.70, blue: 1.0), Color(red: 0.98, green: 0.50, blue: 0.75)]
}
// A string of lights hanging in swags across the full width. Every 0.7 s a different scattering of bulbs dims, so the
// string twinkles; which bulbs dim doesn't follow their colour, so no colour ever goes dark as a whole. With Reduce
// Motion on, the lights stay lit. The frame is tall enough for the lowest bulb and its glow, so nothing is cut off.
struct Garland: View {
  // `at` fixes the moment, for renders; nil follows the clock.
  var at: Date? = nil
  static let height: CGFloat = 42
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.7)) { context in
      let step = reduceMotion ? -1 : Int((at ?? context.date).timeIntervalSinceReferenceDate / 0.7)
      Canvas { gc, size in
        let top = 4.0, sag = 9.0
        let swags = max(2, Int((size.width / 210).rounded())), span = size.width / Double(swags)
        func wireY(_ x: Double) -> Double { top + sag * sin(.pi * (x.truncatingRemainder(dividingBy: span) / span)) }
        var wire = Path()
        wire.move(to: CGPoint(x: 0, y: wireY(0)))
        for x in stride(from: 0.0, through: size.width, by: 3) { wire.addLine(to: CGPoint(x: x, y: wireY(x))) }
        gc.stroke(wire, with: .color(Color(red: 0.16, green: 0.30, blue: 0.20)), lineWidth: 1.6)
        let count = max(6, Int(size.width / 34))
        for i in 0..<count {
          let x = (Double(i) + 0.5) * size.width / Double(count), y = wireY(x)
          let color = Xmas.bulbs[i % Xmas.bulbs.count]
          let on = step < 0 || bulbLit(i, step: step)
          // Glow, then the socket and the bulb hanging under the wire. A dimmed bulb keeps a little colour and glow.
          gc.drawLayer { layer in
            layer.addFilter(.blur(radius: 5))
            layer.fill(
              Path(ellipseIn: CGRect(x: x - 8, y: y + 2, width: 16, height: 18)),
              with: .color(color.opacity(on ? 0.6 : 0.15)))
          }
          gc.fill(
            Path(roundedRect: CGRect(x: x - 2.5, y: y - 1, width: 5, height: 5), cornerRadius: 1),
            with: .color(Color(red: 0.20, green: 0.26, blue: 0.22)))
          gc.fill(Path(ellipseIn: CGRect(x: x - 4, y: y + 3.5, width: 8, height: 11)), with: .color(color.opacity(on ? 1 : 0.5)))
          if on {
            gc.fill(Path(ellipseIn: CGRect(x: x - 2, y: y + 5.5, width: 2.5, height: 3.5)), with: .color(.white.opacity(0.7)))
          }
        }
      }
    }.frame(height: Garland.height).allowsHitTesting(false).accessibilityHidden(true)
  }
}
// A small Santa hat for the logo: red cone, white brim, white bobble.
struct SantaHat: View {
  var body: some View {
    Canvas { gc, size in
      let w = size.width, h = size.height
      var cone = Path()
      cone.move(to: CGPoint(x: w * 0.12, y: h * 0.78))
      cone.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.16), control: CGPoint(x: w * 0.42, y: h * 0.02))
      cone.addLine(to: CGPoint(x: w * 0.88, y: h * 0.78))
      cone.closeSubpath()
      gc.fill(cone, with: .color(Xmas.red))
      gc.fill(
        Path(roundedRect: CGRect(x: 0, y: h * 0.70, width: w, height: h * 0.28), cornerRadius: h * 0.14),
        with: .color(.white))
      gc.fill(Path(ellipseIn: CGRect(x: w * 0.74, y: h * 0.02, width: w * 0.26, height: w * 0.26)), with: .color(.white))
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}
// The app's mark next to the tabs: the menu-bar waveform on the icon's dark tile.
struct Wordmark: View {
  var festive = false
  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "waveform.path").font(.system(size: 12, weight: .bold)).foregroundStyle(blue)
        .frame(width: 26, height: 26)
        .background(
          RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(red: 0.12, green: 0.16, blue: 0.22)))
        .overlay(alignment: .topTrailing) {
          if festive {
            SantaHat().frame(width: 22, height: 18).rotationEffect(.degrees(18)).offset(x: 4, y: -12)
          } else {
            Circle().fill(orange).frame(width: 5, height: 5).offset(x: -4, y: 4)
          }
        }
      Text("EJAJ").font(.system(size: 17, weight: .heavy, design: .rounded)).tracking(0.5)
    }
  }
}
struct Dot: View { var color: Color; var body: some View { Circle().fill(color).frame(width: 6, height: 6) } }
// A help card: what a place shows, as a few short lines, with a button to close it.
struct HelpCard: View {
  var topic: HelpTopic; var size: CGFloat = 13; var close: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: size * 0.6) {
      HStack(spacing: 8) {
        Image(systemName: "questionmark.circle.fill").foregroundStyle(blue)
        Text(topic.title).font(.system(size: size + 2, weight: .semibold))
        Spacer()
        Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(muted)
          .help("Close").keyboardShortcut(.cancelAction)
      }
      ForEach(topic.lines, id: \.self) { line in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Circle().fill(blue).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + size * 0.25 }
          Text(line).fixedSize(horizontal: false, vertical: true)
        }
      }
    }.font(.system(size: size)).padding(size * 1.1).frame(maxWidth: .infinity, alignment: .leading)
      .background(blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(blue.opacity(0.25)))
  }
}
// Opens a place's help the first time it is seen, and remembers that it was.
func firstVisitHelp(_ key: String) -> Bool {
  let seen = UserDefaults.standard.stringArray(forKey: "helpSeen") ?? []
  let r = helpOnFirstVisit(key, seen: seen)
  if r.show { UserDefaults.standard.set(r.seen, forKey: "helpSeen") }
  return r.show
}
struct Panel<Content: View>: View {
  let content: Content; init(@ViewBuilder content: () -> Content) { self.content = content() };
  var body: some View {
    content.padding(20).card(14)
  }
}
// One big number, split by provider underneath when both are shown, then by category.
struct Total: View {
  var title: String; var value: String; var subtitle: String? = nil; var parts: [(String, String)]
  var note: String? = nil; var details: [(String, String)] = []
  // Each platform's share of the value, drawn as one split bar under it. Left out with fewer than two.
  var shares: [(String, Double)] = []
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(muted);
        Text(value).font(.system(size: 32, weight: .semibold, design: .rounded)).tracking(-0.6).lineLimit(1)
          .contentTransition(rolling(reduceMotion)).animation(motion(reduceMotion), value: value)
          .minimumScaleFactor(0.5)
        if let subtitle {
          Text(subtitle).font(.system(size: 12).monospacedDigit()).foregroundStyle(muted).padding(.top, -6)
        }
        let total = shares.reduce(0) { $0 + max(0, $1.1) }
        if shares.count > 1, total > 0 {
          GeometryReader { g in
            HStack(spacing: 2) {
              ForEach(shares.filter { $0.1 > 0 }, id: \.0) { p in
                Capsule().fill(providerColor(p.0))
                  .frame(width: max(3, (g.size.width - 2 * Double(shares.count - 1)) * p.1 / total))
              }
            }
          }.frame(height: 5).padding(.vertical, 2)
        }
        ForEach(parts, id: \.0) { p in
          HStack(spacing: 7) {
            Dot(color: providerColor(p.0)); Text(providerName(p.0)).foregroundStyle(muted); Spacer(); Text(p.1)
          }.font(.system(size: 14).monospacedDigit())
        }
        if !details.isEmpty {
          Divider().opacity(0.5)
          ForEach(details, id: \.0) { d in
            // Long figures shrink to fit a narrow card rather than wrap their unit onto a second line.
            HStack(spacing: 7) {
              Text(d.0).foregroundStyle(muted).lineLimit(1).layoutPriority(1); Spacer(minLength: 4)
              Text(d.1).lineLimit(1).minimumScaleFactor(0.7)
            }.font(.system(size: 13).monospacedDigit())
          }
        }
        if let note { Text(note).font(.system(size: 12)).foregroundStyle(muted) }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}
struct Daily: Identifiable {
  let date: Date; let provider: String; let tokens: Int; let cost: Double; var id: String { "\(date)|\(provider)" }
}
func chartData(_ rows: [UsageRow]) -> [Daily] {
  guard let first = rows.map({ $0.date }).min(), let last = rows.map({ $0.date }).max(),
    var d = dayFormatter.date(from: first), let end = dayFormatter.date(from: last)
  else { return [] }
  var map: [String: (Int, Double)] = [:];
  for r in rows {
    let key = r.date + r.provider; let v = map[key] ?? (0, 0); map[key] = (v.0 + r.tokens, v.1 + r.knownCost)
  }
  var result: [Daily] = []; var cal = Calendar(identifier: .gregorian);
  cal.timeZone = TimeZone(identifier: "Europe/Bratislava")!
  while d <= end {
    for p in Set(rows.map { $0.provider }).sorted() {
      let v = map[dayFormatter.string(from: d) + p] ?? (0, 0);
      result.append(Daily(date: d, provider: p, tokens: v.0, cost: v.1))
    }; d = cal.date(byAdding: .day, value: 1, to: d)!
  }; return result
}
private let chartDateFormatter: DateFormatter = {
  let f = DateFormatter(); f.locale = Locale(identifier: "en_US");
  f.timeZone = TimeZone(identifier: "Europe/Bratislava"); f.dateFormat = "MMM d"; return f
}()
struct Trend: View {
  @ObservedObject var store: UsageStore; @ViewState private var hovered: Date? = nil
  var rows: [UsageRow]; var costMode = false
  func usage(_ r: Daily) -> Double {
    costMode ? store.exchangeRate.convert(r.cost, currency: store.currency) : Double(r.tokens)
  }
  var body: some View {
    let points = chartData(rows)
    let dates = Array(Set(points.map(\.date))).sorted()
    let step = max(1, Int(ceil(Double(max(0, dates.count - 1)) / 6)))
    let ticks = dates.enumerated().filter { $0.offset % step == 0 || $0.offset == dates.count - 1 }.map(\.element)
    let singleProviders = Set(Dictionary(grouping: points, by: \.provider).filter { $0.value.count == 1 }.keys)
    VStack(alignment: .leading, spacing: 10) {
      // Each platform is its own series with a fill that fades towards the axis. Monotone curves never dip
      // below zero between two days.
      Chart {
        ForEach(points) { r in
          let color = providerColor(r.provider)
          AreaMark(
            x: .value("Date", r.date), y: .value("Usage", usage(r)), series: .value("Platform", r.provider),
            stacking: .unstacked
          ).foregroundStyle(
            LinearGradient(colors: [color.opacity(0.32), color.opacity(0.02)], startPoint: .top, endPoint: .bottom)
          ).interpolationMethod(.monotone)
          LineMark(x: .value("Date", r.date), y: .value("Usage", usage(r)), series: .value("Platform", r.provider))
            .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
          if singleProviders.contains(r.provider) {
            PointMark(x: .value("Date", r.date), y: .value("Usage", usage(r))).foregroundStyle(color).symbolSize(45)
          }
        }
        // The hovered day: a dashed rule and a ringed point on each line.
        if let date = hovered {
          RuleMark(x: .value("Date", date)).foregroundStyle(muted.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          ForEach(points.filter { $0.date == date }) { r in
            PointMark(x: .value("Date", r.date), y: .value("Usage", usage(r))).foregroundStyle(surface).symbolSize(150)
            PointMark(x: .value("Date", r.date), y: .value("Usage", usage(r)))
              .foregroundStyle(providerColor(r.provider)).symbolSize(55)
          }
        }
      }.chartLegend(.hidden).chartYScale(
        domain: .automatic(includesZero: true)
      ).chartXScale(range: .plotDimension(startPadding: 12, endPadding: 12)).chartXAxis {
        AxisMarks(values: ticks) { value in
          if let date = value.as(Date.self) {
            AxisValueLabel(
              anchor: date == dates.first ? .topLeading : (date == dates.last ? .topTrailing : .top),
              collisionResolution: .disabled
            ) { Text(chartDateFormatter.string(from: date)).font(.system(size: 9)) }
          }
        }
      }.chartYAxis {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
          AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4])).foregroundStyle(ink.opacity(0.09));
          AxisValueLabel {
            if let v = value.as(Double.self) {
              Text(costMode ? currencyAmount(v, store.currency) : compact(Int(v))).font(.system(size: 9))
                .foregroundStyle(muted)
            }
          }
        }
      }.chartOverlay { proxy in
        GeometryReader { geometry in
          let plot = geometry[proxy.plotAreaFrame]
          ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.clear).contentShape(Rectangle()).onHover { inside in if !inside { hovered = nil } }
              .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                  guard plot.contains(location), let date: Date = proxy.value(atX: location.x - plot.minX) else {
                    hovered = nil; return
                  }
                  hovered = dates.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
                case .ended: hovered = nil
                }
              }
          }
        }
      }.frame(height: 220); detailBar(points: points)
    }
  }
  // Details sit under the chart so they never cover the hovered day.
  @ViewBuilder private func detailBar(points: [Daily]) -> some View {
    let date = hovered; let selected = date.map { d in points.filter { $0.date == d } } ?? []
    let sourceRows = date.map { d in rows.filter { $0.date == dayFormatter.string(from: d) } } ?? []
    HStack(spacing: 16) {
      if let date {
        Text(dayFormatter.string(from: date)).font(.system(size: 11, weight: .semibold))
        ForEach(selected) { p in
          HStack(spacing: 6) {
            Dot(color: providerColor(p.provider)); Text(providerName(p.provider)).foregroundStyle(muted);
            Text(store.money(p.cost)).monospacedDigit()
          }
        }
        Text("Total " + store.money(selected.reduce(0) { $0 + $1.cost })).bold()
        Spacer()
        Text(
          exact(selected.reduce(0) { $0 + $1.tokens }) + " tokens"
            + (sourceRows.contains { $0.cost == nil } ? " · excludes unpriced" : "")
        ).foregroundStyle(muted)
      } else {
        Spacer()
      }
    }.font(.system(size: 11)).lineLimit(1).frame(height: 20)
  }
}
struct HourPoint: Identifiable {
  let hour: Int; let provider: String; let tokens: Int; let cost: Double; var id: String { "\(hour)|\(provider)" }
}
func hourLabel(_ h: Int) -> String { String(format: "%02d:00", h) }
let hourLabels = (0..<24).map(hourLabel)
// Today, hour by hour: stacked bars per provider, details for the hovered hour underneath.
struct Hourly: View {
  @ObservedObject var store: UsageStore; @ViewState private var hovered: Int? = nil
  var rows: [UsageRow]; var costMode = false
  // Hour described under the chart when nothing is hovered; today's current hour unless the caller says otherwise.
  var fallbackHour: Int? = nil
  func usage(_ p: HourPoint) -> Double {
    costMode ? store.exchangeRate.convert(p.cost, currency: store.currency) : Double(p.tokens)
  }
  var points: [HourPoint] {
    var map: [String: (Int, Double)] = [:]
    for r in rows {
      let key = "\(r.hour ?? 0)|\(r.provider)"; let v = map[key] ?? (0, 0)
      map[key] = (v.0 + r.tokens, v.1 + r.knownCost)
    }
    return map.map { k, v in
      let parts = k.split(separator: "|")
      return HourPoint(hour: Int(parts[0]) ?? 0, provider: String(parts[1]), tokens: v.0, cost: v.1)
    }.sorted { ($0.hour, $0.provider) < ($1.hour, $1.provider) }
  }
  var body: some View {
    let points = points
    let currentHour = fallbackHour ?? bratislava.component(.hour, from: Date())
    VStack(alignment: .leading, spacing: 10) {
      // Hours are categories so every one of the 24 slots keeps its place, used or not.
      Chart(points) { p in
        BarMark(x: .value("Hour", hourLabel(p.hour)), y: .value("Usage", usage(p)), width: .ratio(0.62))
          .foregroundStyle(by: .value("Platform", p.provider)).cornerRadius(3)
          .opacity(hovered == nil || hovered == p.hour ? 1 : 0.4)
      }.chartForegroundStyleScale(["gpt": blue, "claude": orange]).chartLegend(.hidden)
        .chartXScale(domain: hourLabels).chartYScale(domain: .automatic(includesZero: true))
        .chartXAxis {
          AxisMarks(values: stride(from: 0, through: 23, by: 3).map(hourLabel)) { value in
            if let label = value.as(String.self) {
              AxisValueLabel { Text(label).font(.system(size: 9)).foregroundStyle(muted) }
            }
          }
        }
        .chartYAxis {
          AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4])).foregroundStyle(ink.opacity(0.09))
            AxisValueLabel {
              if let v = value.as(Double.self) {
                Text(costMode ? currencyAmount(v, store.currency) : compact(Int(v))).font(.system(size: 9))
                  .foregroundStyle(muted)
              }
            }
          }
        }
        .chartOverlay { proxy in
          GeometryReader { geometry in
            let plot = geometry[proxy.plotAreaFrame]
            Rectangle().fill(Color.clear).contentShape(Rectangle())
              .onHover { inside in if !inside { hovered = nil } }
              .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                  guard plot.contains(location), let label: String = proxy.value(atX: location.x - plot.minX),
                    let h = hourLabels.firstIndex(of: label)
                  else { hovered = nil; return }
                  hovered = h
                case .ended: hovered = nil
                }
              }
          }
        }.frame(height: 220)
      detailBar(points: points, fallback: currentHour)
    }
  }
  // Without a hover the bar describes the current hour.
  @ViewBuilder private func detailBar(points: [HourPoint], fallback: Int) -> some View {
    let hour = hovered ?? fallback; let selected = points.filter { $0.hour == hour }
    let unpriced = rows.contains { $0.hour == hour && $0.cost == nil }
    HStack(spacing: 16) {
      Text(String(format: "%02d:00–%02d:00", hour, hour + 1)).font(.system(size: 11, weight: .semibold))
      ForEach(selected) { p in
        HStack(spacing: 6) {
          Dot(color: providerColor(p.provider)); Text(providerName(p.provider)).foregroundStyle(muted)
          Text(store.money(p.cost)).monospacedDigit()
        }
      }
      Text("Total " + store.money(selected.reduce(0) { $0 + $1.cost })).bold()
      Spacer()
      Text(exact(selected.reduce(0) { $0 + $1.tokens }) + " tokens" + (unpriced ? " · excludes unpriced" : ""))
        .foregroundStyle(muted)
    }.font(.system(size: 11)).lineLimit(1).frame(height: 20)
  }
}
// Month grid with the tokens or the API cost of every day, as the Tokens/Cost switch says; the chosen day is shown
// hour by hour underneath. The day and week banners always compare cost.
struct CalendarPanel: View {
  @ObservedObject var store: UsageStore
  var costMode: Bool
  @ViewState private var month = CalendarPanel.startOfMonth(Date())
  @ViewState private var selected = dayFormatter.string(from: Date())
  @ViewState private var hoveredDay: String?
  static func startOfMonth(_ d: Date) -> Date {
    bratislava.date(from: bratislava.dateComponents([.year, .month], from: d))!
  }
  private static let monthFormatter: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "LLLL yyyy"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  private static let dayFormatterLong: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "EEEE d MMMM yyyy"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  struct DayTotal {
    var tokens = 0; var cost = 0.0; var unpriced = false
    var costByProvider: [String: Double] = [:]; var tokensByProvider: [String: Int] = [:]
  }
  // What a day's cell shows, shades by and ranks by.
  private func amount(_ t: DayTotal) -> Double { costMode ? t.cost : Double(t.tokens) }
  var rows: [UsageRow] { store.allRows(provider: store.provider) }
  var totals: [String: DayTotal] {
    var byDay: [String: DayTotal] = [:]
    for r in rows {
      var t = byDay[r.date] ?? DayTotal(); t.tokens += r.tokens; t.tokensByProvider[r.provider, default: 0] += r.tokens
      t.cost += r.knownCost; t.costByProvider[r.provider, default: 0] += r.knownCost
      if r.cost == nil { t.unpriced = true }
      byDay[r.date] = t
    }
    return byDay
  }
  var body: some View {
    let rows = rows, totals = totals
    let cal = bratislava, today = dayFormatter.string(from: Date())
    let monthKey = String(dayFormatter.string(from: month).prefix(7))
    let days = cal.range(of: .day, in: .month, for: month)!.count
    // Monday first: weekday 1 is Sunday.
    let leading = (cal.component(.weekday, from: month) + 5) % 7
    let maxAmount = totals.filter { $0.key.hasPrefix(monthKey) }.map { amount($0.value) }.max() ?? 0
    let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 10) {
          Text("Calendar").font(.system(size: 16, weight: .semibold))
          Spacer()
          // Back to today, shown only once you have moved away from it.
          if monthKey != today.prefix(7) || selected != today {
            Button("Today") {
              month = CalendarPanel.startOfMonth(Date()); selected = today
            }.buttonStyle(ChipStyle())
          }
          Button {
            month = cal.date(byAdding: .month, value: -1, to: month)!
          } label: {
            Image(systemName: "chevron.left")
          }.buttonStyle(ChipStyle()).help("Previous month")
          Text(CalendarPanel.monthFormatter.string(from: month)).font(.system(size: 15, weight: .semibold))
            .frame(width: 124)
          Button {
            month = cal.date(byAdding: .month, value: 1, to: month)!
          } label: {
            Image(systemName: "chevron.right")
          }.buttonStyle(ChipStyle()).disabled(monthKey == today.prefix(7)).help("Next month")
        }
        PlanBanner(store: store)
        LazyVGrid(columns: columns, spacing: 6) {
          ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) { d in
            Text(d).font(.system(size: 12, weight: .medium)).foregroundStyle(muted)
          }
          ForEach(-leading..<0, id: \.self) { _ in Color.clear.frame(height: 68) }
          ForEach(1...days, id: \.self) { d in
            let key = monthKey + String(format: "-%02d", d)
            dayCell(
              d, key: key, total: totals[key], maxAmount: maxAmount, today: today,
              top: maxAmount > 0 && totals[key].map(amount) == maxAmount)
          }
        }
        // In Tokens the cells carry no *, but the chosen day's money below still leaves those tokens out.
        if (costMode && totals.contains(where: { $0.key.hasPrefix(monthKey) && $0.value.unpriced }))
          || totals[selected]?.unpriced == true
        {
          Text("* includes tokens of unpriced models").font(.system(size: 11)).foregroundStyle(muted)
        }
        Divider().opacity(0.5)
        let costs = totals.mapValues(\.cost)
        dayDetail(
          selected, total: totals[selected], rows: rows.filter { $0.date == selected },
          average: dayAverage(costs, on: selected), week: weekAverage(costs, on: selected, today: today))
      }
    }
  }
  // One day of the grid. The fill deepens with the day's tokens or cost (square root, so small days still show), the
  // month's biggest day gets a flame, and with both platforms shown a thin bar splits the day between them.
  private func dayCell(_ d: Int, key: String, total: DayTotal?, maxAmount: Double, today: String, top: Bool)
    -> some View
  {
    let ratio = maxAmount > 0 ? (total.map(amount) ?? 0) / maxAmount : 0
    let future = key > today, isToday = key == today, on = selected == key
    let fill: Color = future ? .clear : total == nil ? ink.opacity(0.035) : blue.opacity(0.08 + 0.52 * ratio.squareRoot())
    let parts = ["claude", "gpt"].compactMap { p -> (String, Double)? in
      let v = costMode ? total?.costByProvider[p] : total?.tokensByProvider[p].map(Double.init)
      return v.flatMap { $0 > 0 ? (p, $0) : nil }
    }
    return Button {
      selected = key
    } label: {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 4) {
          Text(String(d)).font(.system(size: 13, weight: isToday ? .bold : .medium).monospacedDigit())
            .foregroundStyle(isToday ? (store.festive ? .white : canvas) : future ? muted.opacity(0.45) : (total == nil ? muted : ink))
            .padding(.horizontal, isToday ? 5 : 0).frame(minWidth: isToday ? 24 : nil, minHeight: 20)
            .background { if isToday { Capsule().fill(store.festive ? Xmas.red : ink) } }
          Spacer(minLength: 0)
          if store.festive, key.hasSuffix("-12-24") {
            Image(systemName: "gift.fill").font(.system(size: 11)).foregroundStyle(Xmas.red)
          }
          if top {
            Image(systemName: store.festive ? "star.fill" : "flame.fill").font(.system(size: 11))
              .foregroundStyle(store.festive ? Xmas.gold : orange)
          }
        }
        Spacer(minLength: 0)
        if let total {
          Text(costMode ? store.money(total.cost) + (total.unpriced ? "*" : "") : compact(total.tokens))
            .font(.system(size: 16, weight: ratio > 0.6 ? .semibold : .regular, design: .rounded).monospacedDigit())
            .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        if store.provider == "all", parts.count > 1 {
          let sum = parts.reduce(0) { $0 + $1.1 }
          GeometryReader { g in
            HStack(spacing: 1.5) {
              ForEach(parts, id: \.0) { p in
                Capsule().fill(providerColor(p.0)).frame(width: max(2, (g.size.width - 1.5) * p.1 / sum))
              }
            }
          }.frame(height: 3).padding(.top, 4)
        }
      }.padding(8).frame(maxWidth: .infinity, alignment: .leading).frame(height: 68)
        .background(fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(
            on ? ink : future ? ink.opacity(0.07) : ink.opacity(hoveredDay == key ? 0.25 : 0),
            style: StrokeStyle(lineWidth: on ? 1.5 : 1, dash: future && !on ? [3, 3] : []))
        }
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { inside in hoveredDay = inside ? key : (hoveredDay == key ? nil : hoveredDay) }
  }
  private static let shortDay: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "d MMM"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  private func difference(_ amount: Double, _ percent: Int) -> String {
    let sign = amount >= 0 ? "+" : "−"
    return "\(sign)\(store.money(abs(amount))) (\(sign)\(abs(percent))%)"
  }
  @ViewBuilder private func dayDetail(
    _ date: String, total: DayTotal?, rows: [UsageRow], average: DayAverage?, week: WeekAverage?
  ) -> some View {
    let hourly = store.hourlyRows(on: date, provider: store.provider)
    let both = store.provider == "all"
    let title = dayFormatter.date(from: date).map(CalendarPanel.dayFormatterLong.string) ?? date
    HStack(spacing: 16) {
      Text(title).font(.system(size: 15, weight: .semibold))
      Spacer()
      if let total {
        if both {
          ForEach(["claude", "gpt"], id: \.self) { p in
            HStack(spacing: 6) {
              Dot(color: providerColor(p)); Text(providerName(p)).foregroundStyle(muted)
              Text(store.money(store.cost(rows.filter { $0.provider == p }))).monospacedDigit()
            }
          }
        }
        Text(store.money(total.cost) + (total.unpriced ? "*" : "")).font(.system(size: 15, weight: .semibold))
          .monospacedDigit()
        Text(exact(total.tokens) + " tokens").foregroundStyle(muted).monospacedDigit()
      }
    }.font(.system(size: 13))
    if total != nil, let a = average {
      AverageBanner(
        title: "Day", ratio: a.ratio, level: a.level,
        detail: difference(a.difference, a.percent) + " vs the \(a.basis)",
        trailing: (a.weekday.map { "Average \($0)" } ?? "30-day average") + ": " + store.money(a.average)
          + " · \(a.days) \(a.days == 1 ? "day" : "days")")
    }
    if let w = week {
      let start = dayFormatter.date(from: w.monday)!, end = bratislava.date(byAdding: .day, value: 6, to: start)!
      let sameMonth = bratislava.component(.month, from: start) == bratislava.component(.month, from: end)
      AverageBanner(
        title: "Week "
          + (sameMonth
            ? bratislava.component(.day, from: start).description + "–" + CalendarPanel.shortDay.string(from: end)
            : CalendarPanel.shortDay.string(from: start) + " – " + CalendarPanel.shortDay.string(from: end)),
        ratio: w.ratio, level: w.level,
        detail: store.money(w.cost) + ", " + difference(w.difference, w.percent) + " vs the average \(w.span)",
        trailing: "Avg " + store.money(w.fullAverage) + " · \(w.weeks) \(w.weeks == 1 ? "week" : "weeks")")
    }
    if hourly.isEmpty {
      Text(rows.isEmpty ? "No usage on this day" : "No hourly data for this day yet, refresh to collect it")
        .font(.system(size: 12)).foregroundStyle(muted).frame(maxWidth: .infinity).frame(height: 120)
    } else {
      Hourly(
        store: store, rows: hourly, costMode: costMode, fallbackHour: hourly.compactMap(\.hour).max()
      ).id(date)
    }
  }
}
// One line under the calendar day: how a day or week compares with its average, coloured by the ratio.
struct AverageBanner: View {
  var title: String; var ratio: Double; var level: String; var detail: String; var trailing: String
  var body: some View {
    let color =
      ratio >= 1.1
      ? Color(red: 0.30, green: 0.74, blue: 0.45)
      : ratio >= 0.9 ? blue : ratio >= 0.5 ? orange : Color(red: 0.93, green: 0.33, blue: 0.33)
    HStack(spacing: 8) {
      Image(systemName: ratio >= 1.1 ? "arrow.up.right" : ratio >= 0.9 ? "equal.circle.fill" : "arrow.down.right")
        .frame(width: 14)
      Text(title).fontWeight(.semibold).foregroundStyle(ink)
      Text(level).fontWeight(.semibold)
      Text(detail).foregroundStyle(ink).monospacedDigit().layoutPriority(1)
      Spacer(minLength: 12)
      Text(trailing).foregroundStyle(muted).monospacedDigit()
    }.font(.system(size: 13)).foregroundStyle(color).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 8)
      .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
  }
}
// The Claude plan's weekly limit above the calendar: what is left, when it resets, and where the week is heading.
// Red when the week is on course to hit the limit, orange when it would leave a good part of it unused.
struct PlanBanner: View {
  @ObservedObject var store: UsageStore
  var now = Date()
  private static let resetFormatter: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "EEE HH:mm"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  private static let timeFormatter: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "HH:mm"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  private static let red = Color(red: 0.93, green: 0.33, blue: 0.33)
  private func pct(_ v: Double) -> String { String(format: "%.0f%%", v) }
  var body: some View {
    // Numbers from before the weekly reset describe a week that is over, so they give way to a note.
    if let plan = store.plan, let week = plan.weekly, !(week.resetsAt.map { $0 <= now } ?? false) {
      let forecasts = store.limitForecasts(), projected = forecasts.week?.atReset
      let color =
        projected.map { $0 >= 100 ? PlanBanner.red : $0 >= 85 ? blue : orange }
        ?? (week.used >= 90 ? PlanBanner.red : blue)
      HStack(spacing: 10) {
        Image(systemName: "gauge.with.dots.needle.67percent").frame(width: 14)
        Text("Claude week").fontWeight(.semibold).foregroundStyle(ink).fixedSize()
        Text(pct(100 - week.used) + " left").fontWeight(.semibold).fixedSize()
        // Drawn by hand: ProgressView is AppKit-backed and ImageRenderer leaves it blank in renders.
        Capsule().fill(color.opacity(0.25)).frame(width: 90, height: 6).overlay(alignment: .leading) {
          Capsule().fill(color).frame(width: 90 * week.used / 100, height: 6)
        }
        Text(pace(week, forecasts.week)).foregroundStyle(ink).layoutPriority(1)
        Spacer(minLength: 12)
        Text(trailing(plan, five: forecasts.five)).foregroundStyle(muted)
      }.font(.system(size: 13).monospacedDigit()).foregroundStyle(color).lineLimit(1).padding(.horizontal, 12)
        .padding(.vertical, 8).background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
        .help(
          "Claude plan usage as Claude Code's /usage reports it, read every 5 minutes. Click to refresh."
            + (store.limitCapacities().week.map { "\n" + weekCapacityHelp($0) } ?? ""))
        .onTapGesture { store.refreshPlan(force: true) }
    } else if let note = note {
      HStack(spacing: 10) {
        Image(systemName: "gauge.with.dots.needle.0percent").frame(width: 14)
        Text("Claude week").fontWeight(.semibold)
        Text(note)
        Spacer(minLength: 0)
      }.font(.system(size: 13)).foregroundStyle(muted).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 8)
        .background(ink.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
        .onTapGesture { store.refreshPlan(force: true) }
    }
  }
  private var note: String? {
    if let reset = store.plan?.weekly?.resetsAt, reset <= now {
      return "The week reset " + PlanBanner.resetFormatter.string(from: reset) + ", waiting for new numbers"
        + (store.planState == .ok ? "" : " (" + stateText + ")")
    }
    switch store.planState {
    case .loading, .ok, .notSubscription: return nil
    case .signedOut: return "Sign in to Claude Code to see the limit: run claude in Terminal, then /login"
    case .failed(let message): return "Limit unavailable: " + message
    }
  }
  private var stateText: String {
    if case .failed(let message) = store.planState { return message }
    return store.planState == .signedOut ? "sign in to Claude Code" : "no data"
  }
  private func pace(_ week: PlanWindow, _ forecast: LimitForecast?) -> String {
    // "% left" is right before it, so the used share isn't repeated.
    var text = ""
    // The API gives the reset as 05:59:59.555, so round to the minute: "resets Sat 07:00", not 06:59.
    if let reset = week.resetsAt {
      let minute = Date(timeIntervalSince1970: (reset.timeIntervalSince1970 / 60).rounded() * 60)
      text = "resets " + PlanBanner.resetFormatter.string(from: minute)
    }
    if week.used >= 100 { return text + " · limit reached" }
    guard let forecast else { return text }
    // The last 24 hours win when they are faster than the week so far; say so, since it moves with the day.
    let basis = forecast.basis == .recent ? " (24 h pace)" : ""
    if let out = forecast.runsOut { return text + " · runs out ~" + PlanBanner.resetFormatter.string(from: out) + basis }
    return text + " · on pace for " + pct(forecast.atReset) + basis
  }
  private func trailing(_ plan: PlanLimits, five forecast: LimitForecast?) -> String {
    var parts = plan.models.map { "\($0.label) " + pct($0.used) }
    if let five = plan.fiveHour {
      parts.append("5-hour " + pct(five.used) + (forecast?.runsOut.map { " · out ~" + PlanBanner.timeFormatter.string(from: $0) } ?? ""))
    }
    // Old numbers say how old they are: after a failed read, or when no read has worked for 10 minutes.
    if let at = store.planFetched, store.planState != .ok || now.timeIntervalSince(at) > 600 {
      let sameDay = dayFormatter.string(from: at) == dayFormatter.string(from: now)
      parts.append("as of " + (sameDay ? PlanBanner.timeFormatter : PlanBanner.resetFormatter).string(from: at))
    }
    return parts.joined(separator: " · ")
  }
}
struct QuickView: View {
  @ObservedObject var store: UsageStore; var open: () -> Void; var quit: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    let today = store.filtered(days: 1)
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .center) {
        Text("DNES SI PREJEBAL").font(.system(size: 24, weight: .heavy)).tracking(-0.4)
        Spacer()
        Button {
          withAnimation(motion(reduceMotion)) { store.quickHelp.toggle() }
        } label: {
          Image(systemName: store.quickHelp ? "questionmark.circle.fill" : "questionmark.circle").font(.system(size: 17))
        }.buttonStyle(.plain).foregroundStyle(store.quickHelp ? blue : muted).help("Čo tu vidíš")
      }
      // The help takes the figures' place rather than pushing them below the panel's edge. The panel is as tall as the
      // taller of the two (quickViewHeight).
      if store.quickHelp, let topic = helpTopics["quick"] {
        HelpCard(topic: topic, size: 12) { withAnimation(motion(reduceMotion)) { store.quickHelp = false } }
          .transition(unfold(reduceMotion))
      } else {
      VStack(alignment: .leading, spacing: 2) {
        // Ticks up as the day's tokens come in.
        Text(store.money(store.cost(today))).font(
          .system(size: 46, weight: .bold, design: .rounded)
        ).tracking(-1.2).lineLimit(1).minimumScaleFactor(0.5)
          .contentTransition(rolling(reduceMotion))
          .animation(motion(reduceMotion), value: store.cost(today))
        if let usd = store.usdLine(store.cost(today)) {
          Text(usd).font(.system(size: 12).monospacedDigit()).foregroundStyle(muted)
        }
      }
      VStack(spacing: 10) {
        ForEach(["claude", "gpt"], id: \.self) { p in
          HStack {
            Dot(color: providerColor(p));
            Text(p == "gpt" ? "Codex" : "Claude").font(.system(size: 14, weight: .medium)); Spacer();
            Text(exact(store.total(today.filter { $0.provider == p })) + " tokenov").font(
              .system(size: 14, weight: .semibold, design: .rounded))
          }
        }
      }
      let v = dayVerdict(store.countedRows, money: store.money);
      HStack(spacing: 9) {
        Image(systemName: v.icon); Text(v.text).lineLimit(3).fixedSize(horizontal: false, vertical: true)
      }.font(.system(size: 12, weight: .semibold)).foregroundStyle(v.color).padding(.horizontal, 12).padding(
        .vertical, 9
      ).frame(maxWidth: .infinity, alignment: .leading).background(
        v.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
      // Today among the ten dearest days of all time.
      if let rank = todayRank(store.allRows(), today: dayFormatter.string(from: Date())) {
        Label("Dnes si #\(rank) v rebríčku všetkých čias", systemImage: "trophy.fill")
          .font(.system(size: 13, weight: .bold)).foregroundStyle(store.festive ? Xmas.gold : orange)
      }
      if let plan = store.plan, plan.fiveHour != nil || plan.weekly != nil {
        let f = store.limitForecasts(), c = store.limitCapacities(), now = Date()
        VStack(alignment: .leading, spacing: 12) {
          Text("LIMITY CLAUDE").font(.system(size: 11, weight: .heavy)).tracking(0.8).foregroundStyle(muted)
          if let w = plan.fiveHour {
            LimitRow(
              title: "Session (5 h)", used: w.used, line: limitText(w, f.five, now: now, time: slovakClock.string),
              capacity: c.five.map(capacityText))
          }
          if let w = plan.weekly {
            LimitRow(
              title: "Týždeň", used: w.used, line: limitText(w, f.week, now: now, time: slovakTime.string),
              capacity: c.week.map(capacityText))
          }
        }.help(
          "Odhad podľa tempa: pri session posledných 45 minút, pri týždni rýchlejšie z tempa celého týždňa a posledných 24 hodín. Celý limit: koľko tokenov Claude Code sa doň zmestí pri tvojom mixe modelov za posledných 7 dní."
        )
      }
      Button(action: open) {
        HStack {
          Text("Dashboard"); Spacer(); Image(systemName: "arrow.right")
        }.font(.system(size: 13, weight: .medium)).foregroundStyle(ink).padding(.horizontal, 15).frame(height: 40)
          .background(blue.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
      }.buttonStyle(.plain).keyboardShortcut("o")
      }
    }.padding(22).padding(.top, store.festive ? 18 : 0)
      .overlay(alignment: .top) { if store.festive { Garland() } }
      .frame(width: 340).foregroundStyle(ink).preferredColorScheme(store.colorScheme)
  }
}
// The quick view's height: as tall as its figures need (the USD line, a three-line verdict, the rank, the limits, the
// Christmas lights) or as its help card, which takes their place, whichever is taller. On a quiet day without the
// limits the help is the taller one.
@MainActor func quickViewHeight(_ store: UsageStore) -> CGFloat {
  let shown = store.quickHelp
  defer { store.quickHelp = shown }
  return [false, true].map { help in
    store.quickHelp = help
    return NSHostingView(rootView: QuickView(store: store, open: {}, quit: {})).fittingSize.height
  }.max() ?? 0
}
// One Claude limit in the quick view: how much is used and, under it, when it runs out or whether it lasts.
struct LimitRow: View {
  var title: String; var used: Double; var line: (text: String, mood: LimitMood); var capacity: String? = nil
  var body: some View {
    let red = Color(red: 0.93, green: 0.33, blue: 0.33), green = Color(red: 0.30, green: 0.74, blue: 0.45)
    let color: Color = line.mood == .out || line.mood == .runsOut ? red : line.mood == .lasts ? green : muted
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text(title).font(.system(size: 14, weight: .medium)); Spacer()
        Text(String(format: "%.0f %%", used)).font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
      }
      Capsule().fill(color.opacity(0.22)).frame(height: 5).overlay(alignment: .leading) {
        GeometryReader { g in Capsule().fill(color).frame(width: g.size.width * min(used, 100) / 100) }
      }
      Text(line.text).font(.system(size: 12, weight: .medium)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
      if let capacity {
        Text(capacity).font(.system(size: 11).monospacedDigit()).foregroundStyle(muted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
// Spending more is the goal here. Today's API cost against the same weekday over the last 12 weeks,
// falling back to the last 30 days when that weekday has no history yet.
func dayVerdict(_ rows: [UsageRow], money: (Double) -> String) -> (text: String, icon: String, color: Color) {
  var cal = Calendar(identifier: .gregorian); cal.timeZone = dayFormatter.timeZone
  let today = dayFormatter.string(from: Date()), weekday = cal.component(.weekday, from: Date())
  func since(_ days: Int) -> String { dayFormatter.string(from: cal.date(byAdding: .day, value: -days, to: Date())!) }
  var byDay: [String: Double] = [:]; for r in rows { byDay[r.date, default: 0] += r.knownCost }
  let now = byDay[today] ?? 0
  let past = byDay.filter { $0.key < today && $0.value > 0 }
  let sameDay = past.filter {
    $0.key >= since(84) && dayFormatter.date(from: $0.key).map { cal.component(.weekday, from: $0) } == weekday
  }.map(\.value)
  let recent = past.filter { $0.key >= since(30) }.map(\.value)
  // Sunday=1 … Saturday=7, in the dative: "oproti priemernému pondelku".
  let names = [
    "priemernej nedeli", "priemernému pondelku", "priemernému utorku", "priemernej strede",
    "priemernému štvrtku", "priemernému piatku", "priemernej sobote",
  ]
  let vs = sameDay.isEmpty ? "oproti priemeru" : "oproti " + names[weekday - 1]
  let green = Color(red: 0.30, green: 0.74, blue: 0.45), red = Color(red: 0.93, green: 0.33, blue: 0.33)
  if now <= 0 { return ("Kámo no čo? Ideme už konečne niečo prejebať?", "zzz", red) }
  let base = sameDay.isEmpty ? recent : sameDay
  let avg = base.isEmpty ? nil : base.reduce(0, +) / Double(base.count)
  // "+4,20 € (+35 %) oproti priemernému pondelku": how far today is from that average, in money and percent.
  func diff(_ avg: Double) -> String {
    let d = now - avg, sign = d < 0 ? "−" : "+"
    return " " + sign + money(abs(d)) + " (" + sign + "\(Int((abs(d) / avg * 100).rounded())) %) " + vs
  }
  if let record = past.values.max(), now > record {
    let text = "WOHOO! Fess popiči deň, prejebal si viac ako nikdy predtým!!!" + (avg.map(diff) ?? "")
    return (text, "trophy.fill", green)
  }
  guard let avg else { return ("Zatiaľ nemám s čím porovnať", "questionmark.circle", muted) }
  let ratio = now / avg
  if ratio >= 1.5 { return ("Už prejebávaš celkom dosť, vyzerá to fajn." + diff(avg), "flame.fill", green) }
  if ratio > 1.1 { return ("Už prejebávaš celkom dosť, vyzerá to fajn." + diff(avg), "arrow.up.right", green) }
  if ratio >= 0.9 { return ("Celkom popiči, ale limit povolí viac." + diff(avg), "equal.circle.fill", blue) }
  if ratio >= 0.5 { return ("Zatiaľ si prejebal dosť málo, zamakaj." + diff(avg), "arrow.down.right", orange) }
  return ("Neprejebal si skoro nič, musíš dať lock in." + diff(avg), "hand.thumbsdown.fill", red)
}
// Tokens of models without a known price are missing from every cost figure; say so next to the total.
func unpricedNote(_ rows: [UsageRow]) -> String? {
  let unpriced = rows.filter { $0.cost == nil }.reduce(0) { $0 + $1.tokens }
  return unpriced > 0 ? "Excludes \(exact(unpriced)) tokens of unpriced models" : nil
}
struct Dashboard: View {
  @ObservedObject var store: UsageStore
  @ViewState var costMode = false
  @ViewState var showWrapped = false
  @ViewState var recordSpan = RecordSpan.day
  @ViewState var helpTab: String?
  @ViewState var showAddFolder = false
  // The Limits tab shows one platform's weekly limit at a time, Claude when EJAJ opens.
  @ViewState var limitsProvider = "claude"
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  // The last tab is remembered; 1.11 called the Projects tab Analytics.
  @ViewState var tab: String = {
    let saved = UserDefaults.standard.string(forKey: "tab") ?? ""
    return saved == "analytics" ? "projects" : Dashboard.tabs.contains { $0.value == saved } ? saved : "overview"
  }()
  static let tabs: [(value: String, label: String, dot: Color?)] = [
    ("overview", "Overview", nil), ("calendar", "Calendar", nil), ("projects", "Projects", nil),
    ("sessions", "Sessions", nil), ("records", "Records", nil), ("patterns", "Patterns", nil),
    ("limits", "Limits", nil),
  ]
  private static let readableDay: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "d MMM yyyy"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  static func readable(_ day: String) -> String { dayFormatter.date(from: day).map(readableDay.string) ?? day }
  var body: some View {
    let rows = store.rows; let both = store.provider == "all"
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if store.festive { Garland().padding(.horizontal, -28).padding(.top, -26).padding(.bottom, -18) }
        HStack(spacing: 18) {
          Wordmark(festive: store.festive)
          PillPicker(selection: $tab, options: Dashboard.tabs, size: 15).fixedSize()
          Spacer()
          HStack(spacing: 8) {
            if store.updateStatus == .installing {
              Label("Updating…", systemImage: "arrow.down.circle").font(.system(size: 12, weight: .medium))
                .foregroundStyle(muted)
            } else if let release = store.updateOffer {
              UpdateChip(store: store, release: release)
            }
            if let notice = planNotice(store.planState, hasLimits: store.plan != nil) {
              PlanChip(store: store, notice: notice)
            }
            Button {
              withAnimation(motion(reduceMotion)) { helpTab = helpTab == tab ? nil : tab }
            } label: {
              Image(systemName: helpTab == tab ? "questionmark.circle.fill" : "questionmark.circle")
            }.buttonStyle(ChipStyle()).help("What this tab shows")
            Button {
              store.refresh(byUser: true)
            } label: {
              Image(systemName: "arrow.clockwise").rotationEffect(.degrees(store.spinning ? 360 : 0))
                .animation(
                  store.spinning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                  value: store.spinning)
            }.buttonStyle(ChipStyle()).disabled(store.spinning)
              .help("Read the logs again" + (store.lastRefresh.map { ", last read " + Stamp.time.string(from: $0) } ?? ""))
            settingsMenu
            Button {
              store.archive()
            } label: {
              Label(store.archiving ? "Archiving…" : "Archive", systemImage: "archivebox")
            }.buttonStyle(ChipStyle()).disabled(store.archiving).help("Archive the token counts to GitHub")
          }
        }.onChange(of: tab) {
          UserDefaults.standard.set($0, forKey: "tab"); if firstVisitHelp($0) { helpTab = $0 }
        }.onAppear { if firstVisitHelp(tab) { helpTab = tab } }
        HStack(spacing: 12) {
          // Each platform has its own weekly limit, so the Limits tab picks one of them, never All.
          if tab == "limits" {
            PillPicker(
              selection: $limitsProvider, options: ["claude", "gpt"].map { ($0, providerName($0), providerColor($0)) })
          } else {
            PillPicker(
              selection: $store.provider,
              options: [("all", "All", nil), ("claude", "Claude", orange), ("gpt", "Codex", blue)])
          }
          Spacer()
          // The calendar moves by month, so the range doesn't apply there; its days and day chart get the metric.
          if tab == "calendar" {
            PillPicker(selection: $costMode, options: [(false, "Tokens", nil), (true, "Cost", nil)])
              .help("What the days and the hourly chart show")
          } else if tab == "records" {
            PillPicker(
              selection: $recordSpan,
              options: [(RecordSpan.day, "Days", nil), (.week, "Weeks", nil), (.month, "Months", nil)])
              .help("What the records rank")
          } else if tab == "limits" {
            Text("All time").font(.system(size: 12)).foregroundStyle(muted)
          } else {
          PillPicker(
            selection: $store.days,
            options: [(1, "Today", nil), (7, "7 days", nil), (30, "30 days", nil), (90, "90 days", nil), (0, "All time", nil)])
          }
        }.frame(height: 40).glassGroup()
        if let error = store.error { Text(error).font(.system(size: 11)).foregroundStyle(orange) }
        switch store.updateStatus {
        case .checking: Text("Checking GitHub for a newer EJAJ…").font(.system(size: 11)).foregroundStyle(muted)
        case .upToDate:
          Text("EJAJ \(Updater.currentVersion) is the latest version.").font(.system(size: 11)).foregroundStyle(muted)
        case .failed(let message): Text("Update: " + message).font(.system(size: 11)).foregroundStyle(orange)
        default: EmptyView()
        }
        if let r = store.archiveResult {
          Text(r.text).font(.system(size: 11)).foregroundStyle(r.failed ? orange : muted).lineLimit(2).textSelection(
            .enabled)
        }
        if (store.days == 0 && tab != "calendar") || tab == "records" || tab == "limits", let from = store.countFrom {
          Text("All time starts on \(Dashboard.readable(from)), as Count from in the gear menu says.")
            .font(.system(size: 11)).foregroundStyle(muted)
        }
        if let helpTab, helpTab == tab, let topic = helpTopics[helpTab] {
          HelpCard(topic: topic) { withAnimation(motion(reduceMotion)) { self.helpTab = nil } }
            .transition(unfold(reduceMotion))
        }
        // A new tab's content rises into place. The tab picker's animation drives it.
        Group {
          switch tab {
          case "calendar": CalendarPanel(store: store, costMode: costMode)
          case "projects": ProjectsView(store: store)
          case "sessions": SessionsView(store: store)
          case "records": RecordsView(store: store, span: recordSpan)
          case "patterns": PatternsView(store: store)
          case "limits": LimitsView(store: store, provider: limitsProvider)
          default: overview(rows: rows, both: both)
          }
        }.id(tab).transition(arrival(reduceMotion))
      // No width cap: NSHostingView turns the content's maximum size into the window's, and a 1200 cap
      // stopped a title-bar double-click from filling the screen.
      }.padding(28).frame(maxWidth: .infinity)
    }.background(backdrop)
      .foregroundStyle(ink).preferredColorScheme(store.colorScheme).frame(minWidth: 880, minHeight: 560)
      .sheet(isPresented: $showWrapped) { WrappedView(store: store) { showWrapped = false } }
      .sheet(isPresented: $showAddFolder) { AddFolderSheet(store: store) { showAddFolder = false } }
  }
  // Currency, appearance, Count from, session folders, login item and prices. The chip is drawn around the menu,
  // because a borderless menu button ignores a styled label.
  private var settingsMenu: some View {
    Menu {
      Picker("Currency", selection: $store.currency) {
        Text("USD").tag("USD"); Text("EUR").tag("EUR")
      }
      .pickerStyle(.inline)
      Picker("Appearance", selection: $store.theme) {
        Text("Dark").tag("dark"); Text("Light").tag("light"); Text("System").tag("system")
      }.pickerStyle(.inline)
      Picker("Christmas edition", selection: $store.christmas) {
        Text("Auto, 1 Dec – 6 Jan").tag("auto"); Text("On").tag("on"); Text("Off").tag("off")
      }.pickerStyle(.inline)
      let all = store.dataset?.rows ?? [], starts = restarts(all)
      if !starts.isEmpty || store.countFrom != nil {
        Picker("Count from", selection: $store.countFrom) {
          Text("First record" + (all.map(\.date).min().map { ", " + Dashboard.readable($0) } ?? ""))
            .tag(String?.none)
          ForEach(starts, id: \.day) { s in
            Text("\(Dashboard.readable(s.day)), after \(s.idle) idle days").tag(String?.some(s.day))
          }
          if let from = store.countFrom, !starts.contains(where: { $0.day == from }) {
            Text(Dashboard.readable(from)).tag(String?.some(from))
          }
        }.pickerStyle(.inline)
      }
      Menu("Session folders") {
        ForEach(store.sessionFolders, id: \.self) { path in
          Button("Remove " + UsageStore.tilde(path) + (store.folderStatus(path).map { " (\($0))" } ?? "")) {
            store.sessionFolders.removeAll { $0 == path }
          }
        }
        if !store.sessionFolders.isEmpty { Divider() }
        Button("Add folder…") { showAddFolder = true }
      }
      Toggle("Launch at login", isOn: $store.launchAtLogin)
      Toggle("Notifications", isOn: $store.notifications)
      Divider()
      Button("EJAJ Wrapped \(String(WrappedView.year))…") { showWrapped = true }
      Button("Edit prices (pricing.json)…") { store.editPricing() }
      Button("Check for updates") { store.checkForUpdate(force: true) }
    } label: {
      Image(systemName: "gearshape")
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).foregroundStyle(ink)
      .frame(width: 30, height: 30).contentShape(Rectangle()).background(Chip { Color.clear.frame(width: 12, height: 12) }.allowsHitTesting(false))
      .help("Currency, appearance, Count from, session folders, login item, prices")
  }
  @ViewBuilder private func overview(rows: [UsageRow], both: Bool) -> some View {
        // In the Christmas season the year's Wrapped waits at the top.
        if store.festive {
          Button {
            showWrapped = true
          } label: {
            HStack(spacing: 12) {
              Image(systemName: "gift.fill").font(.system(size: 18)).foregroundStyle(Xmas.gold)
              VStack(alignment: .leading, spacing: 2) {
                Text("EJAJ Wrapped \(String(WrappedView.year)) is here").font(.system(size: 16, weight: .semibold))
                Text("Your year with Claude and Codex, one number at a time").font(.system(size: 14)).opacity(0.8)
              }
              Spacer()
              Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
            }.foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 14)
              .background(
                LinearGradient(colors: [Xmas.red.opacity(0.9), Color(red: 0.07, green: 0.32, blue: 0.20)], startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
              ).contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
          let split = breakdown(rows), cost = store.cost(rows)
          HStack(spacing: 16) {
            Total(
              title: "Tokens", value: exact(store.total(rows)),
              parts: both
                ? ["claude", "gpt"].map { p in (p, exact(store.total(rows.filter { $0.provider == p }))) } : [],
              details: tokenDetails(split),
              shares: both ? ["claude", "gpt"].map { p in (p, Double(store.total(rows.filter { $0.provider == p }))) } : [])
            Total(
              title: "API cost", value: store.money(cost), subtitle: store.usdLine(cost),
              parts: both
                ? ["claude", "gpt"].map { p in (p, store.money(store.cost(rows.filter { $0.provider == p }))) } : [],
              note: unpricedNote(rows), details: costDetails(split, store.money),
              shares: both ? ["claude", "gpt"].map { p in (p, store.cost(rows.filter { $0.provider == p })) } : [])
            // Measured against paying the input price for every token the cache read or wrote.
            let cache = cacheEffect(rows), without = cost + cache.net
            Total(
              title: "Cache saved", value: store.money(cache.net),
              subtitle: without > 0 ? percent(cache.net / without) + " off the bill" : nil, parts: [],
              note: unpricedNote(rows) ?? "Against paying the input price for every cached token",
              details: [
                ("Cheaper cache reads", store.money(cache.saved)), ("Dearer cache writes", "−" + store.money(cache.premium)),
                ("Bill without the cache", store.money(without)),
              ])
          }.fixedSize(horizontal: false, vertical: true)
          let hourly = store.hourlyToday(provider: store.provider)
          Panel {
            VStack(alignment: .leading, spacing: 14) {
              HStack(spacing: 16) {
                Text(store.days == 1 ? "Per hour" : "Per day").font(.system(size: 16, weight: .semibold))
                if both {
                  ForEach(["claude", "gpt"], id: \.self) { p in
                    HStack(spacing: 6) {
                      Dot(color: providerColor(p)); Text(providerName(p))
                    }.font(.system(size: 12)).foregroundStyle(muted)
                  }
                }
                Spacer()
                PillPicker(selection: $costMode, options: [(false, "Tokens", nil), (true, "Cost", nil)], size: 11)
              }
              if store.days == 1 {
                if hourly.isEmpty {
                  Text("No data yet").foregroundStyle(muted).frame(maxWidth: .infinity).frame(height: 250)
                } else {
                  Hourly(store: store, rows: hourly, costMode: costMode)
                }
              } else if rows.isEmpty {
                Text("No data").foregroundStyle(muted).frame(maxWidth: .infinity).frame(height: 250)
              } else {
                Trend(store: store, rows: rows, costMode: costMode)
              }
            }
          }
        ModelPanel(store: store)
  }
}
// One line per model over the selected range. Costs are summed per day so dated prices apply correctly.
struct ModelTotal: Identifiable {
  let provider: String; let model: String
  var tokens = 0; var prompt = 0; var cached = 0; var requests = 0; var knownCost = 0.0; var unpriced = false
  var id: String { provider + "|" + model }
  // Share of prompt tokens that were served from the cache.
  var cacheHit: Double? { prompt > 0 ? Double(cached) / Double(prompt) : nil }
}
struct ModelPanel: View {
  @ObservedObject var store: UsageStore
  // The rows to sum; nil uses the dashboard's range and platform.
  var rows: [UsageRow]? = nil
  @ViewState var sort = "tokens"; @ViewState var ascending = false
  @ViewState private var hovered: String?
  var models: [ModelTotal] {
    var m: [String: ModelTotal] = [:]
    for r in rows ?? store.rows {
      var x = m[r.provider + "|" + r.model] ?? ModelTotal(provider: r.provider, model: r.model)
      x.tokens += r.tokens; x.prompt += r.input + r.cached + r.write + r.write1h; x.cached += r.cached;
      x.requests += r.requests
      x.knownCost += r.knownCost
      if r.cost == nil && r.tokens > 0 { x.unpriced = true }
      m[x.id] = x
    }
    return m.values.filter { $0.tokens > 0 }.sorted(by: order)
  }
  // Ties fall back to tokens; models with no known cost and unpriced tokens stay at the bottom either way.
  func order(_ a: ModelTotal, _ b: ModelTotal) -> Bool {
    func optional(_ x: Double?, _ y: Double?) -> Bool {
      guard let x, let y else { return x == nil && y == nil ? a.tokens > b.tokens : x != nil }
      return x == y ? a.tokens > b.tokens : (ascending ? x < y : x > y)
    }
    func costOrder(_ x: ModelTotal, _ y: ModelTotal) -> Bool {
      let xKnown = !x.unpriced || x.knownCost > 0, yKnown = !y.unpriced || y.knownCost > 0
      if xKnown != yKnown { return xKnown }
      return x.knownCost == y.knownCost
        ? x.tokens > y.tokens
        : (ascending ? x.knownCost < y.knownCost : x.knownCost > y.knownCost)
    }
    switch sort {
    case "model":
      let c = modelName(a.model).localizedStandardCompare(modelName(b.model))
      return c == .orderedSame ? a.tokens > b.tokens : (c == (ascending ? .orderedAscending : .orderedDescending))
    case "cost": return costOrder(a, b)
    case "cache": return optional(a.cacheHit, b.cacheHit)
    case "requests": return ascending ? a.requests < b.requests : a.requests > b.requests
    default: return ascending ? a.tokens < b.tokens : a.tokens > b.tokens
    }
  }
  // Clicking the active column flips the direction; a new column starts A→Z for names, largest first for numbers.
  func header(_ title: String, _ key: String) -> some View {
    Button {
      if sort == key { ascending.toggle() } else { sort = key; ascending = key == "model" }
    } label: {
      HStack(spacing: 3) {
        Text(title)
        if sort == key {
          Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold))
        }
      }.foregroundStyle(sort == key ? ink : muted).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  var body: some View {
    let list = models
    let totalCost = list.reduce(0) { $0 + $1.knownCost }, maxCost = list.map(\.knownCost).max() ?? 0
    Panel {
      VStack(alignment: .leading, spacing: 4) {
        Text("Models").font(.system(size: 16, weight: .semibold)).padding(.bottom, 6)
        HStack(spacing: 12) {
          header("Model", "model").frame(maxWidth: .infinity, alignment: .leading)
          header("Tokens", "tokens").frame(width: 130, alignment: .trailing)
          header("Cache hit", "cache").frame(width: 70, alignment: .trailing)
            .help("Share of prompt tokens served from the cache")
          header("Requests", "requests").frame(width: 70, alignment: .trailing)
          Text("Share of cost").foregroundStyle(muted).frame(width: 150, alignment: .leading)
          header("API cost", "cost").frame(width: 90, alignment: .trailing)
        }.font(.system(size: 12, weight: .medium)).foregroundStyle(muted).padding(.horizontal, 8).padding(.bottom, 2)
        ForEach(list) { r in
          HStack(spacing: 12) {
            HStack(spacing: 8) {
              Dot(color: providerColor(r.provider)); Text(modelName(r.model)).fontWeight(.medium).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(exact(r.tokens)).frame(width: 130, alignment: .trailing)
            Text(r.cacheHit.map(percent) ?? "–").foregroundStyle(r.cacheHit == nil ? muted : ink)
              .frame(width: 70, alignment: .trailing)
            Text(exact(r.requests)).frame(width: 70, alignment: .trailing)
            // The bar is scaled to the dearest model, the number is the model's share of the whole bill.
            HStack(spacing: 8) {
              GeometryReader { g in
                Capsule().fill(ink.opacity(0.07)).overlay(alignment: .leading) {
                  Capsule().fill(providerColor(r.provider))
                    .frame(width: maxCost > 0 && r.knownCost > 0 ? max(3, g.size.width * r.knownCost / maxCost) : 0)
                }
              }.frame(width: 100, height: 5)
              Text(
                totalCost > 0 && r.knownCost > 0
                  ? share(Int((r.knownCost * 100).rounded()), of: Int((totalCost * 100).rounded())) : "–")
                .font(.system(size: 12).monospacedDigit()).foregroundStyle(muted)
            }.frame(width: 150, alignment: .leading)
            Text(r.unpriced && r.knownCost == 0 ? "–" : store.money(r.knownCost) + (r.unpriced ? "*" : ""))
              .foregroundStyle(r.unpriced ? muted : ink)
              .frame(width: 90, alignment: .trailing)
          }.font(.system(size: 14).monospacedDigit()).padding(.horizontal, 8).frame(height: 38)
            .background(
              hovered == r.id ? ink.opacity(0.05) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .onHover { inside in hovered = inside ? r.id : (hovered == r.id ? nil : hovered) }
        }
        if list.isEmpty { Text("No data").font(.system(size: 14)).foregroundStyle(muted) }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
// The Analytics tab: what each project cost in the chosen range and platform, then the sessions of one project,
// Shared pieces of the Projects, Sessions and Patterns tabs.
enum Stamp {
  static let short: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "d MMM HH:mm"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  static let long: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "EEE d MMM, HH:mm"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
  static let time: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "HH:mm"; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }()
}
func rangeText(_ days: Int) -> String {
  switch days {
  case 1: return "today"
  case 0: return "all time"
  default: return "last \(days) days"
  }
}
func sessionCount(_ n: Int) -> String { "\(n) \(n == 1 ? "session" : "sessions")" }
func sessionTitle(_ s: SessionUsage) -> String { s.title ?? "Untitled · " + String(s.session.prefix(8)) }
struct UnpricedFootnote: View {
  var body: some View {
    Text("* excludes tokens of unpriced models").font(.system(size: 12)).foregroundStyle(muted).padding(.top, 4)
  }
}
struct EmptyNote: View {
  var text: String
  var body: some View {
    Text(text).font(.system(size: 14)).foregroundStyle(muted).frame(maxWidth: .infinity).frame(height: 100)
  }
}
// A light bar whose length is the share of the largest figure in its list.
struct ShareBar: View {
  var ratio: Double
  var body: some View {
    GeometryReader { g in
      Capsule().fill(ink.opacity(0.85)).frame(width: max(4, g.size.width * min(1, max(0, ratio))), height: 6)
        .frame(maxHeight: .infinity)
    }.frame(height: 14)
  }
}
// A whole row that opens something, lit under the pointer.
struct ClickRow<Content: View>: View {
  var action: () -> Void
  @ViewBuilder var content: Content
  @ViewState private var hovered = false
  var body: some View {
    Button(action: action) {
      content.padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
        .background(hovered ? ink.opacity(0.05) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hovered = $0 }
  }
}
// Back links: every step but the last is a link.
struct Breadcrumb: View {
  var trail: [(label: String, action: () -> Void)]
  var current: String
  var body: some View {
    HStack(spacing: 6) {
      ForEach(Array(trail.enumerated()), id: \.offset) { i, step in
        if i > 0 { Text("/").foregroundStyle(muted.opacity(0.6)) }
        Button(action: step.action) {
          HStack(spacing: 4) {
            if i == 0 { Image(systemName: "chevron.left") }
            Text(step.label)
          }
        }.buttonStyle(.plain).foregroundStyle(muted)
      }
      Text("/").foregroundStyle(muted.opacity(0.6))
      Text(current).lineLimit(1)
    }.font(.system(size: 14, weight: .medium))
  }
}
// A column title that sorts the table; a second click flips the order.
struct SortHeader: View {
  var title: String; var key: String
  @Binding var sort: String; @Binding var ascending: Bool
  var body: some View {
    Button {
      if sort == key { ascending.toggle() } else { sort = key; ascending = key == "session" || key == "project" }
    } label: {
      HStack(spacing: 3) {
        Text(title)
        if sort == key {
          Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold))
        }
      }.foregroundStyle(sort == key ? ink : muted).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}
// Sessions as a sortable table. In the Sessions tab it names each session's project; inside a project it draws
// cost bars instead.
struct SessionTable: View {
  @ObservedObject var store: UsageStore
  var sessions: [SessionTotal]
  var showProject = false
  var select: (String) -> Void
  @ViewState private var sort = "cost"
  @ViewState private var ascending = false
  private var sorted: [SessionTotal] {
    sessions.sorted { a, b in
      switch sort {
      case "session", "project":
        let x = sort == "project" ? a.session.project : sessionTitle(a.session)
        let y = sort == "project" ? b.session.project : sessionTitle(b.session)
        let c = x.localizedStandardCompare(y)
        return c == .orderedSame ? a.cost > b.cost : (c == (ascending ? .orderedAscending : .orderedDescending))
      case "started": return ascending ? a.session.start < b.session.start : a.session.start > b.session.start
      case "length":
        let x = a.session.end.timeIntervalSince(a.session.start), y = b.session.end.timeIntervalSince(b.session.start)
        return ascending ? x < y : x > y
      case "tokens": return ascending ? a.tokens < b.tokens : a.tokens > b.tokens
      default: return a.cost == b.cost ? a.tokens > b.tokens : (ascending ? a.cost < b.cost : a.cost > b.cost)
      }
    }
  }
  var body: some View {
    let list = sorted, maxCost = sessions.map(\.cost).max() ?? 0
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 12) {
        SortHeader(title: "Session", key: "session", sort: $sort, ascending: $ascending)
          .frame(maxWidth: .infinity, alignment: .leading)
        if showProject {
          SortHeader(title: "Project", key: "project", sort: $sort, ascending: $ascending)
            .frame(width: 130, alignment: .leading)
        }
        SortHeader(title: "Started", key: "started", sort: $sort, ascending: $ascending)
          .frame(width: 106, alignment: .leading)
        SortHeader(title: "Length", key: "length", sort: $sort, ascending: $ascending)
          .frame(width: 84, alignment: .trailing)
        SortHeader(title: "Tokens", key: "tokens", sort: $sort, ascending: $ascending)
          .frame(width: 116, alignment: .trailing)
        if !showProject { Color.clear.frame(width: 90) }
        SortHeader(title: "API cost", key: "cost", sort: $sort, ascending: $ascending)
          .frame(width: 96, alignment: .trailing)
        Color.clear.frame(width: 8)
      }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 10)
      // Lazy: a long range holds hundreds of sessions, and building every row at once stalled the switch to the tab.
      LazyVStack(alignment: .leading, spacing: 6) {
      ForEach(list) { s in
        Divider().opacity(0.5)
        ClickRow(action: { select(s.id) }) {
          HStack(spacing: 12) {
            HStack(spacing: 8) {
              Dot(color: providerColor(s.session.provider))
              Text(sessionTitle(s.session)).foregroundStyle(s.session.title == nil ? muted : ink).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if showProject {
              Text(s.session.project).foregroundStyle(muted).lineLimit(1).frame(width: 130, alignment: .leading)
            }
            Text(Stamp.short.string(from: s.session.start)).foregroundStyle(muted).frame(width: 106, alignment: .leading)
            Text(durationText(s.session.end.timeIntervalSince(s.session.start))).foregroundStyle(muted)
              .frame(width: 84, alignment: .trailing)
            Text(exact(s.tokens)).frame(width: 116, alignment: .trailing)
            if !showProject { ShareBar(ratio: maxCost > 0 ? s.cost / maxCost : 0).frame(width: 90) }
            Text(store.money(s.cost) + (s.unpriced ? "*" : "")).frame(width: 96, alignment: .trailing)
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(muted)
              .frame(width: 8)
          }.font(.system(size: 14).monospacedDigit())
        }.help(sessionTitle(s.session))
      }
      }
      if sessions.contains(where: \.unpriced) { UnpricedFootnote() }
    }
  }
}
// One session: what it cost, its tokens, when it ran and the models it used.
struct SessionDetail: View {
  @ObservedObject var store: UsageStore
  var s: SessionTotal
  // The period the rows were cut to, as the Records tab opens a session: ("16 Nov 2026", "on 16 Nov 2026").
  // nil follows the range.
  var period: (title: String, phrase: String)? = nil
  var body: some View {
    let split = breakdown(s.rows), info = s.session
    VStack(alignment: .leading, spacing: 4) {
      Text(sessionTitle(info)).font(.system(size: 22, weight: .semibold)).lineLimit(2)
      HStack(spacing: 8) {
        Dot(color: providerColor(info.provider))
        Text(info.provider == "gpt" ? "Codex" : "Claude Code")
        Text("·"); Text(info.project)
        Text("·"); Text(info.session).textSelection(.enabled)
      }.font(.system(size: 12).monospacedDigit()).foregroundStyle(muted)
    }
    HStack(spacing: 16) {
      Total(
        title: "API cost" + (period.map { " · " + $0.title } ?? (store.days == 0 ? "" : " · " + rangeText(store.days))),
        value: store.money(s.cost),
        subtitle: store.usdLine(s.cost), parts: [], note: unpricedNote(s.rows), details: costDetails(split, store.money))
      Total(title: "Tokens", value: exact(s.tokens), parts: [], details: tokenDetails(split))
      Total(
        title: "Session", value: durationText(info.end.timeIntervalSince(info.start)), parts: [],
        details: [
          ("Started", Stamp.long.string(from: info.start)),
          ("Last request", Stamp.long.string(from: info.end)),
          ("Requests", exact(s.requests)),
          ("Folder", info.folder ?? info.project),
        ])
    }.fixedSize(horizontal: false, vertical: true)
    if let period, s.rows.count < info.rows.count {
      Text("Counts only the part of the session \(period.phrase). The Sessions tab shows the whole session.")
        .font(.system(size: 12)).foregroundStyle(muted)
    } else if period == nil, store.days != 0, s.rows.count < info.rows.count {
      Text("Counts only the part of the session in the \(rangeText(store.days)). All time shows the whole session.")
        .font(.system(size: 12)).foregroundStyle(muted)
    }
    ModelPanel(store: store, rows: s.rows)
  }
}
// The Records tab: the ten dearest days, weeks or months. A period opens the sessions that spent it, and a session
// opens its part of that period. Like the calendar it ignores the range, but not Count from.
struct RecordsView: View {
  @ObservedObject var store: UsageStore
  var span: RecordSpan
  // The open period as "span|from", so switching between days and weeks never opens a week by its Monday.
  @ViewState private var open: String?
  @ViewState private var session: String?
  init(store: UsageStore, span: RecordSpan = .day, open: String? = nil, session: String? = nil) {
    self.store = store; self.span = span
    _open = ViewState(initialValue: open.map { recordKey(span, $0) }); _session = ViewState(initialValue: session)
  }
  private static let weekday = formatter("EEEE"), dayMonth = formatter("d MMM"), monthYear = formatter("LLLL yyyy")
  private static func formatter(_ format: String) -> DateFormatter {
    let f = DateFormatter(); f.dateFormat = format; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }
  var body: some View {
    let rows = store.allRows(provider: store.provider), records = topPeriods(rows, span)
    VStack(alignment: .leading, spacing: 16) {
      if let open, let rank = records.firstIndex(where: { recordKey(span, $0.from) == open }) {
        let r = records[rank]
        let sessions = store.sessions.map {
          // The records start at Count from, so the sessions do too.
          totalsBySession($0, from: max(r.from, store.countFrom ?? ""), through: r.through, provider: store.provider)
        }
        if let s = sessions?.first(where: { $0.id == session }) {
          Breadcrumb(
            trail: [("Records", { self.open = nil; session = nil }), (short(r), { session = nil })],
            current: sessionTitle(s.session))
          SessionDetail(store: store, s: s, period: (short(r), phrase(r)))
        } else {
          Breadcrumb(trail: [("Records", { self.open = nil })], current: "#\(rank + 1) · " + short(r))
          detail(r, rows: rows.filter { r.contains($0.date) }, sessions: sessions)
        }
      } else {
        // A period that left the top 10 (another platform, a later Count from) mustn't open again on its own.
        list(records).onAppear { open = nil; session = nil }
      }
    }
  }
  private func date(_ day: String) -> Date { dayFormatter.date(from: day) ?? Date() }
  // "16 Nov 2026", "Week 9–15 Nov 2026", "Week 27 Oct – 2 Nov 2026", "November 2026".
  private func short(_ r: PeriodRecord) -> String {
    switch span {
    case .day: return Dashboard.readable(r.from)
    case .month: return RecordsView.monthYear.string(from: date(r.from))
    case .week:
      let a = date(r.from), b = date(r.through)
      if r.from.prefix(7) == r.through.prefix(7) {
        return "Week " + String(bratislava.component(.day, from: a)) + "–" + Dashboard.readable(r.through)
      }
      return "Week " + (r.from.prefix(4) == r.through.prefix(4) ? RecordsView.dayMonth.string(from: a) : Dashboard.readable(r.from))
        + " – " + Dashboard.readable(r.through)
    }
  }
  private func long(_ r: PeriodRecord) -> String {
    span == .day ? RecordsView.weekday.string(from: date(r.from)) + " " + short(r) : short(r)
  }
  // How SessionDetail says what it counts: "on 16 Nov 2026", "in the week 9–15 Nov 2026", "in November 2026".
  private func phrase(_ r: PeriodRecord) -> String {
    switch span {
    case .day: return "on " + short(r)
    case .week: return "in the week " + short(r).dropFirst(5)
    case .month: return "in " + short(r)
    }
  }
  private var noun: (one: String, many: String, current: String) {
    switch span {
    case .day: return ("day", "days", "TODAY")
    case .week: return ("week", "weeks", "THIS WEEK")
    case .month: return ("month", "months", "THIS MONTH")
    }
  }
  @ViewBuilder private func list(_ records: [PeriodRecord]) -> some View {
    let maxCost = records.first?.cost ?? 0, today = dayFormatter.string(from: Date())
    let green = Color(red: 0.30, green: 0.74, blue: 0.45)
    Panel {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          Image(systemName: "trophy").foregroundStyle(muted)
          Text("Records").font(.system(size: 16, weight: .semibold))
          Spacer()
          Text("The \(records.count) most expensive \(records.count == 1 ? noun.one : noun.many) · all time")
            .font(.system(size: 12)).foregroundStyle(muted)
        }.padding(.bottom, 6)
        if records.isEmpty { EmptyNote(text: "No priced usage yet") }
        ForEach(Array(records.enumerated()), id: \.element.from) { i, r in
          let now = r.contains(today)
          ClickRow(action: { open = recordKey(span, r.from); session = nil }) {
            HStack(spacing: 16) {
              Text("#\(i + 1)").font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(now ? green : i == 0 ? (store.festive ? Xmas.gold : orange) : i < 3 ? ink : muted)
                .frame(width: 40, alignment: .leading)
              VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                  Text(long(r)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                  if now {
                    Text(noun.current).font(.system(size: 10, weight: .heavy)).tracking(0.6).foregroundStyle(canvas)
                      .padding(.horizontal, 7).padding(.vertical, 2).background(green, in: Capsule())
                  }
                }
                Text(compact(r.tokens) + " tokens").font(.system(size: 12).monospacedDigit()).foregroundStyle(muted)
                  .lineLimit(1)
              }.frame(width: 300, alignment: .leading)
              ShareBar(ratio: maxCost > 0 ? r.cost / maxCost : 0)
              Text(store.money(r.cost) + (r.unpriced ? "*" : ""))
                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                .frame(width: 120, alignment: .trailing)
              Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(muted)
            }
          }.background(now ? green.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        if records.contains(where: \.unpriced) { UnpricedFootnote() }
      }
    }
  }
  @ViewBuilder private func detail(_ r: PeriodRecord, rows: [UsageRow], sessions: [SessionTotal]?) -> some View {
    let split = breakdown(rows)
    Text(long(r)).font(.system(size: 22, weight: .semibold))
    HStack(spacing: 16) {
      Total(
        title: "API cost", value: store.money(r.cost), subtitle: store.usdLine(r.cost), parts: [],
        note: unpricedNote(rows), details: costDetails(split, store.money))
      Total(title: "Tokens", value: exact(r.tokens), parts: [], details: tokenDetails(split))
      Total(
        title: "Sessions", value: exact(sessions?.count ?? 0), parts: [],
        details: [("Requests", exact(rows.reduce(0) { $0 + $1.requests }))]
          + (span == .day ? [] : [("Active days", exact(Set(rows.map(\.date)).count))])
          + (sessions?.max { $0.cost < $1.cost }.map { [("Dearest session", store.money($0.cost))] } ?? []))
    }.fixedSize(horizontal: false, vertical: true)
    if let sessions {
      Panel {
        VStack(alignment: .leading, spacing: 6) {
          Text("Sessions that \(noun.one)").font(.system(size: 16, weight: .semibold)).padding(.bottom, 4)
          if sessions.isEmpty {
            EmptyNote(text: "No session logs left for this \(noun.one)")
          } else {
            SessionTable(store: store, sessions: sessions, showProject: true) { session = $0 }
          }
          // Usage without a session id counts in the period but in no session.
          let missing = r.cost - sessions.reduce(0) { $0 + $1.cost }
          if missing >= 0.005 {
            Text(store.money(missing) + " of this \(noun.one) isn't in any session log EJAJ still reads.")
              .font(.system(size: 12)).foregroundStyle(muted).padding(.top, 4)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    } else {
      NoSessions(store: store)
    }
  }
}
// The Limits tab: one row per weekly limit of Claude or Codex, reset to reset, with what Claude Code or Codex spent
// in it, how far the limit got and what a whole limit cost at that rate. Ignores the range and the platform picker:
// it has its own Claude / Codex one.
struct LimitsView: View {
  @ObservedObject var store: UsageStore
  var provider = "claude"
  var now = Date()
  private var codex: Bool { provider == "gpt" }
  private static let day = formatter("d MMM"), stamp = formatter("EEE d MMM HH:mm")
  private static func formatter(_ format: String) -> DateFormatter {
    let f = DateFormatter(); f.dateFormat = format; f.locale = Locale(identifier: "en_US")
    f.timeZone = dayFormatter.timeZone; return f
  }
  private static let red = Color(red: 0.93, green: 0.33, blue: 0.33)
  private func span(_ w: LimitWeek) -> String {
    LimitsView.day.string(from: roundedToMinute(w.start)) + " – " + LimitsView.day.string(from: roundedToMinute(w.end))
  }
  var body: some View {
    if let weeks = store.limitWeekHistory(provider: provider) {
      let sum = limitSummary(weeks), money = { (v: Double?) in v.map(store.money) ?? "–" }
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 16) {
          Total(
            title: "Average week", value: money(sum.averageCost), parts: [],
            details: [("Finished weeks", exact(sum.weeks)), ("Dearest week", money(sum.dearest))])
          Total(
            title: "Average peak", value: sum.averagePeak.map { String(format: "%.0f %%", $0) } ?? "–", parts: [],
            details: [("Weeks with readings", exact(sum.peaks)), ("Weeks at 100 %", exact(sum.full))])
          Total(
            title: "A whole limit", value: sum.medianLimit.map { "≈ " + store.money($0) } ?? "–",
            subtitle: sum.medianLimit == nil ? nil : "median of the weeks with readings", parts: [],
            details: [
              ("Cheapest week's rate", money(sum.cheapestLimit)), ("Dearest week's rate", money(sum.dearestLimit)),
            ])
        }.fixedSize(horizontal: false, vertical: true)
        table(weeks)
      }
    } else {
      Panel {
        EmptyNote(
          text: codex
            ? "EJAJ hasn't found a Codex weekly limit in the Codex logs. Codex writes it there as you work, on plans "
              + "that have one."
            : "EJAJ hasn't read your Claude weekly limit yet. It needs Claude Code signed in on this Mac.")
      }
    }
  }
  @ViewBuilder private func table(_ weeks: [LimitWeek]) -> some View {
    let green = Color(red: 0.30, green: 0.74, blue: 0.45)
    let maxCost = weeks.map(\.cost).max() ?? 0
    Panel {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          Image(systemName: "gauge.with.dots.needle.67percent").foregroundStyle(muted)
          Text(providerName(provider) + " weekly limits").font(.system(size: 16, weight: .semibold))
          Spacer()
          Text("Reset to reset · " + (codex ? "Codex" : "Claude Code") + " only · all time").font(.system(size: 12))
            .foregroundStyle(muted)
        }.padding(.bottom, 6)
        HStack(spacing: 16) {
          Text("WEEK").frame(width: 230, alignment: .leading)
          Text("LIMIT USED").frame(width: 170, alignment: .leading)
          Text("API COST").frame(maxWidth: .infinity, alignment: .leading)
          Text("PER WHOLE LIMIT").frame(width: 130, alignment: .trailing)
        }.font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(muted).padding(.horizontal, 10)
        ForEach(Array(weeks.enumerated()), id: \.element.end) { i, w in
          let current = i == 0
          HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
              HStack(spacing: 8) {
                Text(span(w)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                if current {
                  Text("THIS WEEK").font(.system(size: 10, weight: .heavy)).tracking(0.6).foregroundStyle(canvas)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(green, in: Capsule())
                }
              }
              Text(compact(w.tokens) + " tokens · " + compact(w.output) + " output")
                .font(.system(size: 12).monospacedDigit()).foregroundStyle(muted).lineLimit(1)
            }.frame(width: 230, alignment: .leading)
              .help(
                LimitsView.stamp.string(from: roundedToMinute(w.start)) + " – "
                  + LimitsView.stamp.string(from: roundedToMinute(w.end)))
            gauge(w).frame(width: 170, alignment: .leading)
            HStack(spacing: 12) {
              Text(store.money(w.cost) + (w.unpriced ? "*" : ""))
                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                .frame(width: 110, alignment: .leading)
              ShareBar(ratio: maxCost > 0 ? w.cost / maxCost : 0)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(w.perLimit.map { "≈ " + store.money($0) + (w.unpriced ? "*" : "") } ?? "–")
              .font(.system(size: 14, weight: .medium).monospacedDigit())
              .foregroundStyle(w.perLimit == nil ? muted : ink)
              .frame(width: 130, alignment: .trailing)
              .help(
                w.perLimit == nil
                  ? "Needs the limit read at 5 % or more that week"
                  : "What 100 % of the weekly limit cost at this week's rate")
          }.padding(.horizontal, 10).padding(.vertical, 8)
            .background(current ? green.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        if weeks.contains(where: \.unpriced) { UnpricedFootnote() }
      }
    }
  }
  // How far the limit got, as a bar out of 100 %. The current week shows where it stands now. Colours as in the Claude
  // week banner: red at the limit, blue for a week used well, orange for a good part of it left unused.
  @ViewBuilder private func gauge(_ w: LimitWeek) -> some View {
    if let peak = w.peak {
      let color = peak >= 100 ? LimitsView.red : peak >= 85 ? blue : orange
      HStack(spacing: 8) {
        Capsule().fill(color.opacity(0.25)).frame(width: 100, height: 6).overlay(alignment: .leading) {
          Capsule().fill(color).frame(width: 100 * min(peak, 100) / 100, height: 6)
        }
        Text(String(format: "%.0f %%", peak)).font(.system(size: 13, weight: .semibold).monospacedDigit())
          .foregroundStyle(color)
      }
    } else if w.tokens == 0 {
      Text("–").font(.system(size: 12)).foregroundStyle(muted)
    } else {
      Text("not read").font(.system(size: 12)).foregroundStyle(muted)
        .help(
          codex
            ? "EJAJ found no reading of the plan's weekly limit in the Codex logs for that week."
            : "EJAJ wasn't reading the limit that week. It keeps each week's peak from now on.")
    }
  }
}
struct NoSessions: View {
  @ObservedObject var store: UsageStore
  var body: some View {
    Panel { EmptyNote(text: store.busy ? "Reading sessions…" : "No session data yet. Refresh to read the sessions.") }
  }
}
// The Projects tab: what each project cost in the chosen range and platform, then one project's sessions, then
// one session. Projects come from the session's working folder (see projectOf).
struct ProjectsView: View {
  @ObservedObject var store: UsageStore
  @ViewState private var project: String?
  @ViewState private var session: String?
  @ViewState private var renaming = false
  // The project whose row was right-clicked for Rename…, which opens the popover on that row.
  @ViewState private var renamingRow: String?
  init(store: UsageStore, project: String? = nil, session: String? = nil) {
    self.store = store; _project = ViewState(initialValue: project); _session = ViewState(initialValue: session)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let totals = store.sessionTotals() {
        let projects = totalsByProject(totals)
        if let p = projects.first(where: { $0.name == project }) {
          if let s = p.sessions.first(where: { $0.id == session }) {
            Breadcrumb(
              trail: [("Projects", { project = nil; session = nil }), (p.name, { session = nil })],
              current: sessionTitle(s.session))
            SessionDetail(store: store, s: s)
          } else {
            HStack(spacing: 10) {
              Breadcrumb(trail: [("Projects", { project = nil })], current: p.name)
              Button {
                renaming = true
              } label: {
                Label("Rename", systemImage: "pencil")
              }.buttonStyle(ChipStyle()).help("Give this project a name of your own")
                .popover(isPresented: $renaming, arrowEdge: .bottom) {
                  RenameProject(project: p) { name in
                    project = store.renameProject(p, to: name); renaming = false
                  }
                }
              Spacer()
            }
            projectDetail(p)
          }
        } else {
          projectList(projects)
        }
      } else {
        NoSessions(store: store)
      }
    }
  }
  @ViewBuilder private func projectList(_ projects: [ProjectTotal]) -> some View {
    let maxCost = projects.map(\.cost).max() ?? 0
    let total = projects.reduce(0) { $0 + $1.cost }
    Panel {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          Image(systemName: "folder").foregroundStyle(muted)
          Text("Projects").font(.system(size: 16, weight: .semibold))
          Spacer()
          Text(
            "\(projects.count) \(projects.count == 1 ? "project" : "projects") · "
              + sessionCount(projects.reduce(0) { $0 + $1.sessions.count }) + " · " + store.money(total)
              + (projects.contains(where: \.unpriced) ? "*" : "") + " · " + rangeText(store.days)
          ).font(.system(size: 12).monospacedDigit()).foregroundStyle(muted)
        }.padding(.bottom, 6)
        if projects.isEmpty { EmptyNote(text: "No sessions in this range") }
        ForEach(projects) { p in
          ClickRow(action: { project = p.name; session = nil }) {
            HStack(spacing: 16) {
              VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(sessionCount(p.sessions.count) + " · " + compact(p.tokens) + " tokens")
                  .font(.system(size: 12).monospacedDigit()).foregroundStyle(muted).lineLimit(1)
              }.frame(width: 230, alignment: .leading)
              ShareBar(ratio: maxCost > 0 ? p.cost / maxCost : 0)
              Text(store.money(p.cost) + (p.unpriced ? "*" : "")).font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(muted).frame(width: 100, alignment: .trailing)
              Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(muted)
            }
          }.help(p.folders.isEmpty ? p.name : p.folders.joined(separator: "\n"))
            .contextMenu { Button("Rename…") { renamingRow = p.name } }
            .popover(
              isPresented: Binding(get: { renamingRow == p.name }, set: { if !$0 { renamingRow = nil } }),
              arrowEdge: .bottom
            ) {
              RenameProject(project: p) { name in store.renameProject(p, to: name); renamingRow = nil }
            }
        }
        if projects.contains(where: \.unpriced) { UnpricedFootnote() }
      }
    }
  }
  private func providerParts(_ sessions: [SessionTotal], _ value: (SessionTotal) -> Double, _ text: (Double) -> String)
    -> [(String, String)]
  {
    guard Set(sessions.map(\.session.provider)).count > 1 else { return [] }
    return ["claude", "gpt"].map { p in
      (p, text(sessions.filter { $0.session.provider == p }.reduce(0) { $0 + value($1) }))
    }
  }
  @ViewBuilder private func projectDetail(_ p: ProjectTotal) -> some View {
    let rows = p.sessions.flatMap(\.rows), split = breakdown(rows)
    HStack(spacing: 16) {
      Total(
        title: "API cost · " + rangeText(store.days), value: store.money(p.cost), subtitle: store.usdLine(p.cost),
        parts: providerParts(p.sessions, \.cost, store.money), note: unpricedNote(rows),
        details: costDetails(split, store.money))
      Total(
        title: "Tokens", value: exact(p.tokens),
        parts: providerParts(p.sessions, { Double($0.tokens) }, { exact(Int($0)) }), details: tokenDetails(split))
      Total(
        title: "Sessions", value: exact(p.sessions.count), parts: [],
        details: [
          ("Requests", exact(p.sessions.reduce(0) { $0 + $1.requests })),
          ("Average session", store.money(p.cost / Double(max(1, p.sessions.count)))),
          ("Last activity", Stamp.short.string(from: p.last)),
        ] + p.folders.prefix(3).map { ("Folder", $0) })
    }.fixedSize(horizontal: false, vertical: true)
    Panel {
      VStack(alignment: .leading, spacing: 6) {
        Text("Sessions").font(.system(size: 16, weight: .semibold)).padding(.bottom, 4)
        SessionTable(store: store, sessions: p.sessions) { session = $0 }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
// The Sessions tab: what is running now, the range's record sessions, and every session across projects.
struct SessionsView: View {
  @ObservedObject var store: UsageStore
  @ViewState private var session: String?
  @ViewState private var search = ""
  var now = Date()
  init(store: UsageStore, session: String? = nil, now: Date = Date()) {
    self.store = store; _session = ViewState(initialValue: session); self.now = now
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let totals = store.sessionTotals() {
        if let s = totals.first(where: { $0.id == session }) {
          Breadcrumb(trail: [("Sessions", { session = nil })], current: sessionTitle(s.session))
          SessionDetail(store: store, s: s)
        } else {
          running(store.todayTotals(), all: totals)
          if !totals.isEmpty { records(totals) }
          all(totals)
        }
      } else {
        NoSessions(store: store)
      }
    }
  }
  // Sessions with a request in the last 10 minutes, with what they cost today and in total. This ignores the
  // range: a session resumed after days is still running now. There is no rate per hour, because the logs don't
  // say how long a session actually worked between its first and last request.
  @ViewBuilder private func running(_ today: [SessionTotal], all totals: [SessionTotal]) -> some View {
    let live = runningSessions(today, now: now)
    let todayKey = dayFormatter.string(from: now)
    Panel {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          LiveDot(on: !live.isEmpty)
          Text("Running now").font(.system(size: 16, weight: .semibold))
          Spacer()
          if live.isEmpty, let last = (today + totals).max(by: { $0.session.end < $1.session.end }) {
            Text(
              "Last request " + Stamp.short.string(from: last.session.end) + " in " + sessionTitle(last.session)
            ).font(.system(size: 12)).foregroundStyle(muted).lineLimit(1)
          } else if !live.isEmpty {
            Text("Requests in the last 10 minutes").font(.system(size: 12)).foregroundStyle(muted)
          }
        }
        ForEach(live) { s in
          let started = dayFormatter.string(from: s.session.start) == todayKey
          let total = s.session.rows.reduce(0) { $0 + $1.knownCost }
          ClickRow(action: { session = s.id }) {
            HStack(spacing: 14) {
              Dot(color: providerColor(s.session.provider))
              VStack(alignment: .leading, spacing: 2) {
                Text(sessionTitle(s.session)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(
                  s.session.project + " · since "
                    + (started ? Stamp.time : Stamp.short).string(from: s.session.start)
                )
                .font(.system(size: 12).monospacedDigit()).foregroundStyle(muted).lineLimit(1)
              }.frame(maxWidth: .infinity, alignment: .leading)
              VStack(alignment: .trailing, spacing: 2) {
                Text(store.money(s.cost) + " today")
                  .font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                if !started { Text(store.money(total) + " in total").font(.system(size: 12).monospacedDigit()).foregroundStyle(muted) }
              }
              Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(muted)
            }
          }
        }
      }
    }
  }
  // The range's record sessions; each opens the session. No "longest": a session resumed weeks later spans weeks
  // without running for them, and the logs don't say how long it actually worked.
  @ViewBuilder private func records(_ totals: [SessionTotal]) -> some View {
    let dearest = totals.max { $0.cost < $1.cost }!
    let busiest = totals.max { $0.requests < $1.requests }!
    let biggest = totals.max { $0.tokens < $1.tokens }!
    HStack(spacing: 16) {
      record("Most expensive", icon: "flame.fill", value: store.money(dearest.cost), dearest)
      record("Most requests", icon: "arrow.left.arrow.right", value: exact(busiest.requests), busiest)
      record("Most tokens", icon: "square.stack.3d.up.fill", value: compact(biggest.tokens), biggest)
    }.fixedSize(horizontal: false, vertical: true)
  }
  private func record(_ title: String, icon: String, value: String, _ s: SessionTotal) -> some View {
    Button {
      session = s.id
    } label: {
      Panel {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(orange)
            Text(title).foregroundStyle(muted)
          }.font(.system(size: 14, weight: .medium))
          Text(value).font(.system(size: 28, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
          Text(sessionTitle(s.session)).font(.system(size: 14, weight: .medium)).lineLimit(1)
          Text(s.session.project + " · " + Stamp.short.string(from: s.session.start))
            .font(.system(size: 12).monospacedDigit()).foregroundStyle(muted).lineLimit(1)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).help("Open this session")
  }
  @ViewBuilder private func all(_ totals: [SessionTotal]) -> some View {
    let query = search.trimmingCharacters(in: .whitespaces)
    let shown = query.isEmpty ? totals : totals.filter {
      sessionTitle($0.session).localizedCaseInsensitiveContains(query)
        || $0.session.project.localizedCaseInsensitiveContains(query)
    }
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 10) {
          Text("All sessions").font(.system(size: 16, weight: .semibold))
          Text(sessionCount(shown.count) + " · " + store.money(shown.reduce(0) { $0 + $1.cost }) + " · "
            + rangeText(store.days)).font(.system(size: 12).monospacedDigit()).foregroundStyle(muted)
          Spacer()
          SearchField(text: $search, prompt: "Search titles and projects")
        }
        if shown.isEmpty {
          EmptyNote(text: query.isEmpty ? "No sessions in this range" : "No session matches “\(query)”")
        } else {
          SessionTable(store: store, sessions: shown, showProject: true) { session = $0 }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
// Green and breathing while something runs, grey otherwise.
struct LiveDot: View {
  var on: Bool
  @ViewState private var pulse = false
  var body: some View {
    Circle().fill(on ? Color(red: 0.30, green: 0.74, blue: 0.45) : muted.opacity(0.5)).frame(width: 8, height: 8)
      .overlay {
        if on {
          Circle().stroke(Color(red: 0.30, green: 0.74, blue: 0.45), lineWidth: 1.5).scaleEffect(pulse ? 2.2 : 1)
            .opacity(pulse ? 0 : 0.8)
        }
      }
      .onAppear { if on { withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true } } }
  }
}
struct SearchField: View {
  @Binding var text: String
  var prompt: String
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(muted)
      TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 14))
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(muted)
        }.buttonStyle(.plain).help("Clear the search")
      }
    }.padding(.horizontal, 10).frame(width: 240, height: 30)
      .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ink.opacity(0.055)))
      .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(ink.opacity(0.07)))
  }
}
// Patterns on Today: one tile per hour in two rows of twelve, darker for more spent, with the cost written in.
// Hours still to come are outlined, the current hour is ringed.
struct TodayHours: View {
  @ObservedObject var store: UsageStore
  var now = Date()
  @ViewState private var hovered: Int?
  var body: some View {
    let today = dayFormatter.string(from: now), current = bratislava.component(.hour, from: now)
    let rows = store.hourlyInRange().filter { $0.date == today }
    let weekday = (bratislava.component(.weekday, from: now) + 5) % 7
    let hours = weekHourGrid(rows).cells[weekday]
    let top = hours.map(\.cost).max() ?? 0, total = hours.reduce(0) { $0 + $1.cost }
    let busiest = top > 0 ? hours.firstIndex { $0.cost == top } : nil
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 8) {
          Image(systemName: "clock").foregroundStyle(muted)
          Text("Today, hour by hour").font(.system(size: 14, weight: .semibold))
          Spacer()
          Text(
            store.money(total) + " so far" + (busiest.map { " · busiest hour " + hourLabel($0) } ?? "")
          ).font(.system(size: 11).monospacedDigit()).foregroundStyle(muted)
        }
        VStack(spacing: 8) {
          ForEach([0, 12], id: \.self) { start in
            HStack(spacing: 8) {
              ForEach(start..<start + 12, id: \.self) { h in
                tile(h, hours[h], top: top, current: current)
              }
            }
          }
        }
        detail(hovered ?? current, hours)
      }
    }
  }
  private func tile(_ h: Int, _ cell: WeekHour, top: Double, current: Int) -> some View {
    let future = h > current, on = hovered == h
    let fill: Color =
      future ? .clear : cell.cost > 0 ? orange.opacity(0.12 + 0.78 * (cell.cost / top).squareRoot()) : ink.opacity(0.04)
    return VStack(alignment: .leading, spacing: 0) {
      Text(hourLabel(h)).font(.system(size: 10, weight: h == current ? .bold : .medium).monospacedDigit())
        .foregroundStyle(future ? muted.opacity(0.5) : cell.cost > 0 ? ink : muted)
      Spacer(minLength: 0)
      if cell.cost > 0 {
        Text(store.money(cell.cost)).font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
          .lineLimit(1).minimumScaleFactor(0.6)
      }
    }.padding(8).frame(maxWidth: .infinity, alignment: .leading).frame(height: 76)
      .background(fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(
          on || h == current ? ink : future ? ink.opacity(0.08) : .clear,
          style: StrokeStyle(lineWidth: on || h == current ? 1.5 : 1, dash: future && !on ? [3, 3] : []))
      }
      .onHover { inside in hovered = inside ? h : (hovered == h ? nil : hovered) }
  }
  // The hovered hour, or the current one.
  private func detail(_ h: Int, _ hours: [WeekHour]) -> some View {
    let cell = hours[h]
    return HStack(spacing: 12) {
      Text(String(format: "%02d:00–%02d:00", h, h + 1)).fontWeight(.semibold)
      Text(store.money(cell.cost)).monospacedDigit()
      Spacer()
      Text(exact(cell.tokens) + " tokens · " + exact(cell.requests) + " requests").foregroundStyle(muted).monospacedDigit()
    }.font(.system(size: 11)).lineLimit(1).frame(height: 18)
  }
}
// The Patterns tab: when in the week the money goes, as a weekday × hour heatmap with totals along both edges.
struct PatternsView: View {
  @ObservedObject var store: UsageStore
  @ViewState private var hovered: (day: Int, hour: Int)?
  private static let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
  private static let longDays = ["Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays"]
  // With Today chosen a week grid would be one lit row out of seven, so today gets its own larger view.
  var body: some View {
    if store.days == 1 { TodayHours(store: store) } else { week }
  }
  @ViewBuilder private var week: some View {
    let rows = store.hourlyInRange()
    let grid = weekHourGrid(rows)
    let maxCell = grid.cells.flatMap { $0.map(\.cost) }.max() ?? 0
    let dayTotals = grid.cells.map { $0.reduce(0) { $0 + $1.cost } }
    let hourTotals = (0..<24).map { h in grid.cells.reduce(0) { $0 + $1[h].cost } }
    let maxDay = dayTotals.max() ?? 0, maxHour = hourTotals.max() ?? 0
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
          Image(systemName: "clock").foregroundStyle(muted)
          Text("When you work").font(.system(size: 14, weight: .semibold))
          Spacer()
          if maxCell > 0, let peak = peak(grid.cells) {
            Text("Busiest hour: \(PatternsView.days[peak.0]) \(hourLabel(peak.1)) · " + rangeText(store.days))
              .font(.system(size: 11).monospacedDigit()).foregroundStyle(muted)
          }
        }
        if rows.isEmpty {
          EmptyNote(text: "No hourly data in this range")
        } else {
          VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<7, id: \.self) { d in
              HStack(spacing: 3) {
                Text(PatternsView.days[d]).font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
                  .frame(width: 30, alignment: .leading)
                ForEach(0..<24, id: \.self) { h in
                  let c = grid.cells[d][h].cost
                  let on = hovered.map { $0.day == d && $0.hour == h } ?? false
                  RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(c > 0 ? orange.opacity(0.12 + 0.88 * (c / maxCell).squareRoot()) : ink.opacity(0.04))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? ink : .clear, lineWidth: 1.5))
                    .frame(height: 22).frame(maxWidth: .infinity)
                    .onHover { inside in
                      if inside { hovered = (d, h) } else if hovered.map({ $0.day == d && $0.hour == h }) ?? false { hovered = nil }
                    }
                }
                // The weekday's total, scaled to the busiest weekday.
                HStack(spacing: 6) {
                  Capsule().fill(orange.opacity(0.8)).frame(width: dayTotals[d] > 0 ? max(2, 70 * dayTotals[d] / maxDay) : 0, height: 5)
                  Spacer(minLength: 0)
                  Text(store.money(dayTotals[d])).font(.system(size: 10).monospacedDigit()).foregroundStyle(muted)
                }.frame(width: 140)
              }
            }
            // The hour's total across the week, as small columns under the grid.
            HStack(alignment: .bottom, spacing: 3) {
              Color.clear.frame(width: 30, height: 1)
              ForEach(0..<24, id: \.self) { h in
                VStack(spacing: 3) {
                  RoundedRectangle(cornerRadius: 2).fill(orange.opacity(0.8))
                    .frame(height: maxHour > 0 ? max(hourTotals[h] > 0 ? 2 : 0, 28 * hourTotals[h] / maxHour) : 0)
                  Text(h % 3 == 0 ? String(format: "%02d", h) : " ").font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(muted)
                }.frame(maxWidth: .infinity, alignment: .bottom).frame(height: 44, alignment: .bottom)
              }
              Color.clear.frame(width: 140, height: 1)
            }.padding(.top, 4)
          }
          detail(grid)
        }
      }
    }
  }
  private func peak(_ cells: [[WeekHour]]) -> (Int, Int)? {
    var best: (Int, Int)?; var top = 0.0
    for d in 0..<7 { for h in 0..<24 where cells[d][h].cost > top { top = cells[d][h].cost; best = (d, h) } }
    return best
  }
  // Under the grid: the hovered cell, or how to read the grid.
  @ViewBuilder private func detail(_ grid: (cells: [[WeekHour]], days: [Int])) -> some View {
    HStack(spacing: 12) {
      if let h = hovered {
        let cell = grid.cells[h.day][h.hour], n = grid.days[h.day]
        Text(PatternsView.longDays[h.day] + String(format: " %02d:00–%02d:00", h.hour, h.hour + 1)).fontWeight(.semibold)
        Text(store.money(cell.cost)).monospacedDigit()
        if n > 0 {
          Text(
            "about " + store.money(cell.cost / Double(n)) + " a day over \(n) "
              + (n == 1 ? String(PatternsView.longDays[h.day].dropLast()) : PatternsView.longDays[h.day]).lowercased())
            .foregroundStyle(muted)
        }
        Spacer()
        Text(exact(cell.tokens) + " tokens · " + exact(cell.requests) + " requests").foregroundStyle(muted)
          .monospacedDigit()
      } else {
        Text("Each square is one hour of the week, darker for more spent in the chosen range. Hover one for details.")
          .foregroundStyle(muted)
        Spacer()
      }
    }.font(.system(size: 11)).lineLimit(1).frame(height: 18)
  }
}
// EJAJ Wrapped: the year in pages, one number at a time, ending on a card to share.
struct WrappedView: View {
  @ObservedObject var store: UsageStore
  var close: () -> Void
  @ViewState var page = 0
  @ViewState private var shared: String?
  static var year: Int { wrappedYear(Date()) }
  var data: Wrapped {
    wrapped(
      year: WrappedView.year, rows: store.countedRows, hourly: counted(store.dataset?.hourly ?? [], from: store.countFrom),
      sessions: store.sessions ?? [], countFrom: store.countFrom)
  }
  static let tints: [Color] = [
    Color(red: 0.55, green: 0.09, blue: 0.13), Color(red: 0.07, green: 0.32, blue: 0.20),
    Color(red: 0.10, green: 0.19, blue: 0.42), Color(red: 0.47, green: 0.32, blue: 0.06),
    Color(red: 0.30, green: 0.13, blue: 0.42), Color(red: 0.55, green: 0.09, blue: 0.13),
    Color(red: 0.07, green: 0.32, blue: 0.20), Color(red: 0.10, green: 0.19, blue: 0.42),
    Color(red: 0.12, green: 0.14, blue: 0.18),
  ]
  var body: some View {
    let w = data, last = WrappedView.tints.count - 1
    VStack(spacing: 0) {
      ZStack(alignment: .top) {
        LinearGradient(
          colors: [WrappedView.tints[page], WrappedView.tints[page].opacity(0.55)], startPoint: .topLeading,
          endPoint: .bottomTrailing
        ).background(Color.black)
        Garland().allowsHitTesting(false)
        WrappedPage(w: w, page: page, money: store.money).padding(.horizontal, 44).padding(.top, 54).padding(.bottom, 24)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).id(page)
          .transition(.opacity)
      }.foregroundStyle(.white).environment(\.colorScheme, .dark)
      HStack(spacing: 10) {
        Button("Close", action: close).keyboardShortcut(.cancelAction)
        Spacer()
        HStack(spacing: 6) {
          ForEach(0...last, id: \.self) { i in
            Circle().fill(i == page ? ink : muted.opacity(0.35)).frame(width: 6, height: 6)
          }
        }
        Spacer()
        if page == last {
          if let shared { Text(shared).font(.system(size: 11)).foregroundStyle(muted) }
          Button("Copy image") { shared = WrappedView.copy(w, store) ? "Copied" : "Couldn't make the image" }
          Button("Save image…") { shared = WrappedView.save(w, store) }
        }
        Button {
          withAnimation(.easeOut(duration: 0.2)) { page = max(0, page - 1) }
        } label: {
          Image(systemName: "chevron.left")
        }.disabled(page == 0).keyboardShortcut(.leftArrow, modifiers: [])
        Button {
          withAnimation(.easeOut(duration: 0.2)) { page = min(last, page + 1) }
        } label: {
          Image(systemName: "chevron.right")
        }.disabled(page == last).keyboardShortcut(.rightArrow, modifiers: [])
      }.padding(.horizontal, 16).padding(.vertical, 12).background(canvas)
    }.frame(width: 680, height: 560)
  }
  @MainActor static func image(_ w: Wrapped, _ store: UsageStore) -> NSImage? {
    let renderer = ImageRenderer(content: WrappedCard(w: w, money: store.money))
    renderer.scale = 2
    return renderer.nsImage
  }
  @MainActor static func copy(_ w: Wrapped, _ store: UsageStore) -> Bool {
    guard let image = image(w, store) else { return false }
    NSPasteboard.general.clearContents(); return NSPasteboard.general.writeObjects([image])
  }
  // What happened, for the line next to the buttons; nil when the save was cancelled.
  @MainActor static func save(_ w: Wrapped, _ store: UsageStore) -> String? {
    guard let image = image(w, store), let tiff = image.tiffRepresentation,
      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    else { return "Couldn't make the image" }
    let panel = NSSavePanel(); panel.nameFieldStringValue = "EJAJ-Wrapped-\(w.year).png"
    panel.allowedContentTypes = [.png]
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    do { try png.write(to: url); return "Saved" } catch { return "Couldn't save: " + error.localizedDescription }
  }
}
private let wrappedDay: DateFormatter = {
  let f = DateFormatter(); f.dateFormat = "EEEE d MMMM"; f.locale = Locale(identifier: "en_US")
  f.timeZone = dayFormatter.timeZone; return f
}()
private let weekdayNames = ["Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays"]
func wrappedDayText(_ day: String) -> String { dayFormatter.date(from: day).map(wrappedDay.string) ?? day }
// One page of Wrapped: a small line, one big figure, and what it means.
struct WrappedPage: View {
  var w: Wrapped; var page: Int; var money: (Double) -> String
  private func lead(_ t: String) -> some View { Text(t).font(.system(size: 18, weight: .semibold)).opacity(0.85) }
  private func big(_ t: String) -> some View {
    Text(t).font(.system(size: 76, weight: .heavy, design: .rounded)).tracking(-2).lineLimit(1).minimumScaleFactor(0.4)
  }
  private func note(_ t: String) -> some View {
    Text(t).font(.system(size: 17, weight: .medium)).opacity(0.85).fixedSize(horizontal: false, vertical: true)
  }
  private func bars(_ items: [WrappedAmount], label: @escaping (String) -> String) -> some View {
    let top = items.first?.cost ?? 0
    return VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(items.prefix(5).enumerated()), id: \.offset) { _, item in
        HStack(spacing: 12) {
          Text(label(item.name)).font(.system(size: 15, weight: .semibold)).lineLimit(1).frame(width: 170, alignment: .leading)
          GeometryReader { g in
            Capsule().fill(.white.opacity(0.85)).frame(width: max(4, g.size.width * (top > 0 ? item.cost / top : 0)), height: 8)
              .frame(maxHeight: .infinity)
          }.frame(height: 16)
          Text(money(item.cost)).font(.system(size: 15, weight: .medium).monospacedDigit()).frame(width: 110, alignment: .trailing)
        }
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      switch page {
      case 0:
        Text("EJAJ Wrapped").font(.system(size: 22, weight: .bold)).opacity(0.9)
        Text(String(w.year)).font(.system(size: 150, weight: .black, design: .rounded)).tracking(-6)
        note(w.activeDays > 0 ? "Your year with Claude and Codex, in numbers. Use → to go on." : "No usage this year yet.")
      case 1:
        lead("This year you spent")
        big(money(w.cost))
        note(
          "on \(compact(w.tokens)) tokens in \(exact(w.requests)) requests, over \(w.activeDays) days of use"
            + (w.activeDays > 0 ? ". That's \(money(w.cost / Double(w.activeDays))) on a day you worked." : "."))
        if w.unpricedTokens > 0 {
          Text("Leaves out \(compact(w.unpricedTokens)) tokens of models without a price.").font(.system(size: 13)).opacity(0.7)
        }
        if w.providers.count > 1 {
          HStack(spacing: 18) {
            ForEach(w.providers, id: \.name) { p in
              HStack(spacing: 6) { Circle().fill(providerColor(p.name)).frame(width: 9, height: 9); Text(providerName(p.name) + " " + money(p.cost)) }
            }
          }.font(.system(size: 15, weight: .semibold)).padding(.top, 6)
        }
      case 2:
        lead("The prompt cache saved you")
        big(money(w.cache.net))
        note(
          "Without it the bill would have been \(money(w.cost + w.cache.net))"
            + (w.cost + w.cache.net > 0 ? ", so it took \(percent(w.cache.net / (w.cost + w.cache.net))) off." : "."))
      case 3:
        lead("Your biggest day")
        big(w.topDay.map { wrappedDayText($0.name) } ?? "–")
        note(w.topDay.map { money($0.cost) + " in a single day." } ?? "")
      case 4:
        lead("Where it went")
        big(w.projects.first?.name ?? "–")
        note(
          w.projects.first.map { "\(money($0.cost)) in \(sessionCount($0.count)), the most of your \(w.projects.count) projects." } ?? "")
        bars(w.projects) { $0 }.padding(.top, 10)
      case 5:
        lead("Your most expensive session")
        Text(w.topSession.map { sessionTitle($0.session) } ?? "–").font(.system(size: 40, weight: .heavy, design: .rounded))
          .lineLimit(3).minimumScaleFactor(0.5)
        note(
          w.topSession.map {
            money($0.cost) + " in " + $0.session.project + ", started " + Stamp.short.string(from: $0.session.start) + "."
          } ?? "")
      case 6:
        lead("Your model of the year")
        big(w.models.first.map { modelName($0.name) } ?? "–")
        note(w.models.first.map { "\(percent($0.cost / max(w.cost, 0.0001))) of the bill, in \(exact($0.count)) requests." } ?? "")
        bars(w.models) { modelName($0) }.padding(.top, 10)
      case 7:
        lead("You work hardest on")
        big(w.busiestWeekday.map { weekdayNames[$0] } ?? "–")
        note(
          (w.busiestHour.map { "Around \(hourLabel($0)) most of all. " } ?? "")
            + (w.streak > 1
              ? "Your longest streak: \(w.streak) days in a row, up to \(w.streakEnd.map(wrappedDayText) ?? "")." : ""))
      default:
        WrappedCard(w: w, money: money).frame(maxWidth: .infinity, alignment: .center)
      }
    }
  }
}
// The card to share: the year's numbers on one image.
struct WrappedCard: View {
  var w: Wrapped; var money: (Double) -> String
  private func cell(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.system(size: 12, weight: .medium)).opacity(0.7)
      Text(value).font(.system(size: 20, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("EJAJ Wrapped \(String(w.year))").font(.system(size: 16, weight: .bold))
        Spacer()
        Image(systemName: "waveform.path").font(.system(size: 14, weight: .bold)).foregroundStyle(blue)
      }
      Text(money(w.cost)).font(.system(size: 54, weight: .heavy, design: .rounded)).tracking(-1)
      Text(
        "spent on \(compact(w.tokens)) tokens over \(w.activeDays) days"
          + (w.unpricedTokens > 0 ? ", not counting \(compact(w.unpricedTokens)) without a price" : "")
      ).font(.system(size: 14)).opacity(0.75)
        .padding(.top, -10)
      Grid(horizontalSpacing: 18, verticalSpacing: 14) {
        GridRow {
          cell("Cache saved", money(w.cache.net))
          cell("Biggest day", w.topDay.map { money($0.cost) } ?? "–")
          cell("Longest streak", w.streak > 0 ? "\(w.streak) days" : "–")
        }
        GridRow {
          cell("Top project", w.projects.first?.name ?? "–")
          cell("Top model", w.models.first.map { modelName($0.name) } ?? "–")
          cell("Busiest", w.busiestWeekday.map { String(weekdayNames[$0].dropLast()) } ?? "–")
        }
      }
    }.padding(26).frame(width: 560).foregroundStyle(.white)
      .background(
        LinearGradient(
          colors: [Color(red: 0.55, green: 0.09, blue: 0.13), Color(red: 0.07, green: 0.30, blue: 0.20)],
          startPoint: .topLeading, endPoint: .bottomTrailing),
        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
  }
}
// Gear menu > Session folders > Add folder…: a typed path, the folder picker, or a folder the search found.
struct AddFolderSheet: View {
  @ObservedObject var store: UsageStore
  var close: () -> Void
  @ViewState var path = ""
  @ViewState var problem: String?
  // nil while the search runs.
  @ViewState var found: [FoundFolder]?
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Add a session folder").font(.system(size: 17, weight: .semibold))
      Text(
        "For apps that run Claude with their own config folder. Type its path, choose it, or add one EJAJ found."
      ).font(.system(size: 12)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        TextField("~/Library/Application Support/ChatCut", text: $path)
          .textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
          .onSubmit(add).onChange(of: path) { _ in problem = nil }
        // A picked folder is added right away, as before 1.16.1; the field shows it if it can't be.
        Button("Choose…") { if let picked = UsageStore.chooseFolder() { path = UsageStore.tilde(picked); add() } }
        Button("Add", action: add).keyboardShortcut(.defaultAction)
          .disabled(path.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(orange) }
      Divider()
      Text("Found on this Mac").font(.system(size: 13, weight: .semibold))
      if let found {
        if found.isEmpty {
          Text(
            "No other folders with Claude sessions where apps usually keep them. Ask the app where it keeps its "
              + "Claude sessions and type the path above."
          ).font(.system(size: 12)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        } else {
          VStack(spacing: 6) {
            ForEach(found) { folder in
              HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(muted)
                Text(UsageStore.tilde(folder.path)).font(.system(size: 12, design: .monospaced))
                  .lineLimit(1).truncationMode(.middle).help(folder.path)
                Spacer(minLength: 8)
                Text("\(folder.logs) log\(folder.logs == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(muted)
                if store.sessionFolders.contains(folder.path) {
                  Text("Added").font(.system(size: 12)).foregroundStyle(muted)
                } else {
                  Button("Add") { problem = store.addSessionFolder(folder.path) }
                }
              }
            }
          }
        }
      } else {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text("Looking for Claude sessions…").font(.system(size: 12)).foregroundStyle(muted)
        }
      }
      Text("EJAJ already reads ~/.claude, ~/.config/claude and CLAUDE_CONFIG_DIR, so apps using those are counted.")
        .font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Done", action: close).keyboardShortcut(.cancelAction)
      }
    }.padding(24).frame(width: 600).foregroundStyle(ink)
      .task {
        let home = FileManager.default.homeDirectoryForCurrentUser, skip = store.readFolders
        found = await Task.detached(priority: .userInitiated) { findSessionFolders(home: home, skip: skip) }.value
      }
  }
  private func add() {
    problem = store.addSessionFolder(path)
    if problem == nil { close() }
  }
}
// The Rename popover in a project's detail. An empty name gives the project back the name EJAJ found.
struct RenameProject: View {
  var project: ProjectTotal
  var save: (String) -> Void
  @ViewState private var name = ""
  var body: some View {
    let found = project.originals.joined(separator: ", ")
    VStack(alignment: .leading, spacing: 10) {
      Text("Rename project").font(.system(size: 13, weight: .semibold))
      TextField(found, text: $name).textFieldStyle(.roundedBorder).frame(width: 300).onSubmit { save(name) }
      Text("Found as " + found + ". Leave it empty to use that name again.")
        .font(.system(size: 11)).foregroundStyle(muted).lineLimit(3).truncationMode(.middle)
        .frame(width: 300, alignment: .leading)
      HStack {
        if project.originals != [project.name] { Button("Use found name") { save("") } }
        Spacer()
        Button("Save") { save(name) }.keyboardShortcut(.defaultAction)
      }
    }.padding(16).onAppear { name = project.name }
  }
}
