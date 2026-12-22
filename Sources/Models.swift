import Foundation

struct UsageRow: Codable, Identifiable {
  var date: String; var provider: String; var model: String; var source: String
  var input: Int = 0; var cached: Int = 0; var write: Int = 0; var write1h: Int = 0; var output: Int = 0;
  var requests: Int = 0
  // Set only on the hourly rows (Dataset.hourly); daily rows leave it nil.
  var hour: Int? = nil
  // Price modifiers every request in the row shares, joined with "+": "fast", "long" and "us". nil is the list price.
  var tier: String? = nil
  // Server-side web searches, billed per search on top of the tokens.
  var searches: Int? = nil
  var id: String {
    "\(date)|\(provider)|\(model)|\(source)" + (tier.map { "|\($0)" } ?? "") + (hour.map { "|\($0)" } ?? "")
  }
  var tokens: Int { input + cached + write + write1h + output }
  // The API cost by category in USD, with the row's modifiers applied. nil when the model has no price.
  var costParts: CostParts? {
    guard let p = Pricing.rates(model, on: date) else { return nil }
    let m = Pricing.multipliers(model, tier: tier)
    return CostParts(
      input: Double(input) * p[0] * m.input / 1_000_000,
      write: (Double(write) * p[2] + Double(write1h) * p[4]) * m.input / 1_000_000,
      read: Double(cached) * p[1] * m.input / 1_000_000, output: Double(output) * p[3] * m.output / 1_000_000,
      search: searchCost)
  }
  var cost: Double? { costParts?.total }
  // Searches have a known price even when this model's token rates are unknown.
  var searchCost: Double { Double(searches ?? 0) * Pricing.webSearch }
  var knownCost: Double { cost ?? searchCost }
}
struct CostParts: Equatable {
  var input = 0.0; var write = 0.0; var read = 0.0; var output = 0.0; var search = 0.0
  var total: Double { input + write + read + output + search }
  static func + (a: CostParts, b: CostParts) -> CostParts {
    CostParts(
      input: a.input + b.input, write: a.write + b.write, read: a.read + b.read, output: a.output + b.output,
      search: a.search + b.search)
  }
}
// Tokens and API cost of some rows by category. Cache writes add the 5-minute and 1-hour writes together.
struct Breakdown: Equatable {
  var input = 0; var write = 0; var read = 0; var output = 0; var searches = 0; var cost = CostParts()
  var tokens: Int { input + write + read + output }
}
func breakdown(_ rows: [UsageRow]) -> Breakdown {
  rows.reduce(into: Breakdown()) { b, r in
    b.input += r.input; b.write += r.write + r.write1h; b.read += r.cached; b.output += r.output
    b.searches += r.searches ?? 0
    b.cost = b.cost + (r.costParts ?? CostParts(search: r.searchCost))
  }
}
struct Dataset: Codable {
  var version: Int = 1; var updatedAt: String; var timezone: String = "Europe/Bratislava"; var rows: [UsageRow];
  var skipped: Int = 0; var unreadable: Int = 0
  // Per-hour rows for every day, for the calendar and the Today chart. Older snapshots have none.
  var hourly: [UsageRow]? = nil
  // One entry per agent session, for the Analytics tab. Snapshots before 1.11 have none.
  var sessions: [SessionUsage]? = nil
  // How many log files each session folder from the gear menu gave, keyed by the path as added. A folder that
  // doesn't exist has no entry.
  var folderLogs: [String: Int]? = nil
  // The highest Codex weekly percentage of each weekly window, from the rate limits Codex writes into its logs, for
  // the Limits tab. Snapshots before 1.27 have none.
  var codexWeekPeaks: [WeekPeak]? = nil
}
struct RefreshDecision: Equatable { var adopt: Bool; var persist: Bool }
func refreshDecision(current: Dataset?, incoming: Dataset) -> RefreshDecision {
  let complete = incoming.unreadable == 0
  return RefreshDecision(adopt: current == nil || complete, persist: complete)
}
// One agent session: a Claude Code conversation with its subagents, or a Codex thread with the threads it spawned.
// Its rows are per day, model and tier, like Dataset.rows. Only the session's title and the project's name and folder
// are kept, never a prompt.
struct SessionUsage: Codable, Identifiable {
  var provider: String; var session: String
  var project: String
  var folder: String? = nil  // the project's folder, ~ for the home folder; nil for scratch and temporary folders
  var title: String? = nil
  var start: Date; var end: Date  // the first and the last request
  var rows: [UsageRow]
  // The project's own name when the user renamed it (renamingProjects); nil otherwise. Never saved by the collector.
  var originalProject: String? = nil
  var id: String { provider + "|" + session }
}
// Renames a project in the Projects tab, or gives it back the name EJAJ found when the new name is empty or that name.
// Every found name shown as this project is renamed: the ones with sessions in the range (originals) and any other
// that was given the same name, so a merged project never splits outside the range. Returns the names and the
// project's name after the change.
func projectRename(
  _ names: [String: String], name current: String, originals: [String], to typed: String
) -> (names: [String: String], name: String) {
  let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
  var names = names
  let all = Set(originals).union(names.filter { $0.value == current }.map(\.key))
  for original in all { names[original] = name.isEmpty || name == original ? nil : name }
  return (names, name.isEmpty ? (originals.first ?? current) : name)
}
// Project names the user gave in the Projects tab, keyed by the name EJAJ found (often a folder name such as a long
// hash). Renaming two projects to one name makes them one project, like two folders with the same name.
func renamingProjects(_ sessions: [SessionUsage], _ names: [String: String]) -> [SessionUsage] {
  sessions.map { s in
    let original = s.originalProject ?? s.project
    var s = s
    if let name = names[original], !name.isEmpty, name != original {
      s.originalProject = original; s.project = name
    } else {
      s.originalProject = nil; s.project = original
    }
    return s
  }
}
// The project a working folder belongs to: the git repository around it, with a Claude Code worktree counted as the
// repository it came from. Folders outside a repository are their own project. Claude's and Codex's scratch folders
// are grouped as Scratch, temporary folders as Temporary.
struct ProjectRef: Equatable { var name: String; var folder: String? }
func projectOf(cwd: String?, home: String, isRepo: (String) -> Bool) -> ProjectRef {
  guard var path = cwd, path.hasPrefix("/") else { return ProjectRef(name: "Unknown folder", folder: nil) }
  while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
  if path.contains("/Library/Application Support/Claude/scratch-workspaces/") || path.hasPrefix(home + "/Documents/Codex/")
  {
    return ProjectRef(name: "Scratch", folder: nil)
  }
  let inHome = path == home || path.hasPrefix(home + "/")
  for tmp in ["/tmp", "/private/tmp", "/var/folders", "/private/var/folders"]
  where !inHome && (path == tmp || path.hasPrefix(tmp + "/")) {
    return ProjectRef(name: "Temporary", folder: nil)
  }
  if let r = path.range(of: "/.claude/worktrees/") { path = String(path[..<r.lowerBound]) }
  var root = path, dir = path
  while dir != home, dir != "/", !dir.isEmpty {
    if isRepo(dir) { root = dir; break }
    dir = (dir as NSString).deletingLastPathComponent
  }
  if root == home { return ProjectRef(name: "Home folder", folder: "~") }
  let folder = root.hasPrefix(home + "/") ? "~" + root.dropFirst(home.count) : root
  return ProjectRef(name: (root as NSString).lastPathComponent, folder: folder)
}
// A session's rows in the chosen days and platform. Sessions without any are left out.
struct SessionTotal: Identifiable {
  var session: SessionUsage; var rows: [UsageRow]
  var cost = 0.0; var tokens = 0; var requests = 0
  // Some rows are of a model without a price, so the cost leaves them out.
  var unpriced = false
  var id: String { session.id }
}
func totalsBySession(_ sessions: [SessionUsage], from: String?, through: String, provider: String) -> [SessionTotal] {
  sessions.compactMap { s -> SessionTotal? in
    guard provider == "all" || s.provider == provider else { return nil }
    let rows = s.rows.filter { r in r.date >= (from ?? "") && r.date <= through }
    guard !rows.isEmpty else { return nil }
    return SessionTotal(
      session: s, rows: rows, cost: rows.reduce(0) { $0 + $1.knownCost }, tokens: rows.reduce(0) { $0 + $1.tokens },
      requests: rows.reduce(0) { $0 + $1.requests }, unpriced: rows.contains { $0.cost == nil })
  }
}
// The Records tab ranks days, weeks (Monday to Sunday) or months, dearest first: a tie goes to more tokens, then to the
// later period. Periods without any priced cost are left out. `from` and `through` are yyyy-MM-dd days.
enum RecordSpan: String { case day, week, month }
struct PeriodRecord: Equatable {
  var from: String; var through: String; var cost = 0.0; var tokens = 0; var unpriced = false
  func contains(_ day: String) -> Bool { day >= from && day <= through }
}
// The first and last day of the period a day falls in.
func period(of day: String, _ span: RecordSpan) -> (from: String, through: String) {
  guard span != .day, let date = dayFormatter.date(from: day) else { return (day, day) }
  let cal = bratislava
  let start: Date, end: Date
  if span == .week {
    // Sunday=1 … Saturday=7, so Monday is (weekday + 5) % 7 days back.
    start = cal.date(byAdding: .day, value: -((cal.component(.weekday, from: date) + 5) % 7), to: date)!
    end = cal.date(byAdding: .day, value: 6, to: start)!
  } else {
    start = cal.date(from: cal.dateComponents([.year, .month], from: date))!
    end = cal.date(byAdding: DateComponents(month: 1, day: -1), to: start)!
  }
  return (dayFormatter.string(from: start), dayFormatter.string(from: end))
}
// Which record is open, as "week|2026-11-16": a day and the week starting on it never share a key.
func recordKey(_ span: RecordSpan, _ from: String) -> String { span.rawValue + "|" + from }
// Today's place among the ten dearest days of all time, from 1. nil when it isn't among them.
func todayRank(_ rows: [UsageRow], today: String) -> Int? {
  topPeriods(rows).firstIndex { $0.from == today }.map { $0 + 1 }
}
func topPeriods(_ rows: [UsageRow], _ span: RecordSpan = .day, limit: Int = 10) -> [PeriodRecord] {
  var spans: [String: (from: String, through: String)] = [:]
  var byPeriod: [String: PeriodRecord] = [:]
  for r in rows {
    let p = spans[r.date] ?? period(of: r.date, span); spans[r.date] = p
    var d = byPeriod[p.from] ?? PeriodRecord(from: p.from, through: p.through); d.tokens += r.tokens
    d.cost += r.knownCost
    if r.cost == nil { d.unpriced = true }
    byPeriod[p.from] = d
  }
  let sorted = byPeriod.values.filter { $0.cost > 0 }.sorted {
    $0.cost != $1.cost ? $0.cost > $1.cost : $0.tokens != $1.tokens ? $0.tokens > $1.tokens : $0.from > $1.from
  }
  return Array(sorted.prefix(limit))
}
// Sessions grouped by project name, most expensive first. Two folders with the same name count as one project.
struct ProjectTotal: Identifiable {
  var name: String; var folders: [String] = []; var sessions: [SessionTotal] = []
  var cost = 0.0; var tokens = 0; var last = Date.distantPast
  var unpriced: Bool { sessions.contains(where: \.unpriced) }
  // The names EJAJ found for the projects shown under this one: one, or more when they were renamed to one name.
  var originals: [String] { Set(sessions.map { $0.session.originalProject ?? $0.session.project }).sorted() }
  var id: String { name }
}
func totalsByProject(_ sessions: [SessionTotal]) -> [ProjectTotal] {
  var byName: [String: ProjectTotal] = [:]
  for s in sessions {
    var p = byName[s.session.project] ?? ProjectTotal(name: s.session.project)
    if let f = s.session.folder, !p.folders.contains(f) { p.folders.append(f) }
    p.sessions.append(s); p.cost += s.cost; p.tokens += s.tokens; p.last = max(p.last, s.session.end)
    byName[p.name] = p
  }
  return byName.values.map { p in
    var p = p; p.folders.sort(); p.sessions.sort { $0.cost == $1.cost ? $0.session.end > $1.session.end : $0.cost > $1.cost }
    return p
  }.sorted { $0.cost == $1.cost ? ($0.tokens == $1.tokens ? $0.name < $1.name : $0.tokens > $1.tokens) : $0.cost > $1.cost }
}
// What the prompt cache did to the bill: cache reads cost less than fresh input (saved), cache writes cost more
// (premium). Both are measured against paying the input price for those tokens, with the row's modifiers.
struct CacheEffect: Equatable {
  var saved = 0.0; var premium = 0.0
  var net: Double { saved - premium }
  static func + (a: CacheEffect, b: CacheEffect) -> CacheEffect {
    CacheEffect(saved: a.saved + b.saved, premium: a.premium + b.premium)
  }
}
extension UsageRow {
  var cacheEffect: CacheEffect? {
    guard let p = Pricing.rates(model, on: date) else { return nil }
    let m = Pricing.multipliers(model, tier: tier).input
    return CacheEffect(
      saved: Double(cached) * (p[0] - p[1]) * m / 1_000_000,
      premium: (Double(write) * (p[2] - p[0]) + Double(write1h) * (p[4] - p[0])) * m / 1_000_000)
  }
}
func cacheEffect(_ rows: [UsageRow]) -> CacheEffect { rows.reduce(CacheEffect()) { $0 + ($1.cacheEffect ?? CacheEffect()) } }
// Hourly rows summed into a week: [weekday][hour], Monday first, Bratislava time. Also how many distinct days of each
// weekday had any usage, for per-day averages.
struct WeekHour: Equatable { var cost = 0.0; var tokens = 0; var requests = 0 }
func weekHourGrid(_ hourly: [UsageRow]) -> (cells: [[WeekHour]], days: [Int]) {
  var cells = Array(repeating: Array(repeating: WeekHour(), count: 24), count: 7)
  var seen = Array(repeating: Set<String>(), count: 7)
  let cal = bratislava
  for r in hourly {
    guard let h = r.hour, (0..<24).contains(h), let d = dayFormatter.date(from: r.date) else { continue }
    let w = (cal.component(.weekday, from: d) + 5) % 7
    cells[w][h].cost += r.knownCost; cells[w][h].tokens += r.tokens; cells[w][h].requests += r.requests
    seen[w].insert(r.date)
  }
  return (cells, seen.map(\.count))
}
// Sessions whose last request is at most `within` seconds before `now`, newest first.
func runningSessions(_ sessions: [SessionTotal], now: Date, within: TimeInterval = 600) -> [SessionTotal] {
  sessions.filter { now.timeIntervalSince($0.session.end) <= within && $0.session.end <= now.addingTimeInterval(60) }
    .sorted { $0.session.end > $1.session.end }
}
// The Christmas edition's season in Bratislava: 1 December to 6 January (Epiphany), both included.
func christmasSeason(_ date: Date) -> Bool {
  let c = bratislava.dateComponents([.month, .day], from: date)
  return c.month == 12 || (c.month == 1 && (c.day ?? 99) <= 6)
}
// Whether a bulb of the Christmas garland is lit at a twinkle step: about four in five are, scattered by a hash of the
// bulb and the step, so which ones dim has nothing to do with their colour.
func bulbLit(_ bulb: Int, step: Int) -> Bool {
  var h = UInt64(truncatingIfNeeded: bulb) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(truncatingIfNeeded: step) &* 0xBF58_476D_1CE4_E5B9
  h ^= h >> 31; h = h &* 0x94D0_49BB_1331_11EB; h ^= h >> 29
  return h % 5 != 0
}
// "45 min", "2 h 13 min", "3 d 4 h". Under a minute is "<1 min".
func durationText(_ seconds: TimeInterval) -> String {
  let minutes = Int(max(0, seconds) / 60)
  if minutes < 1 { return "<1 min" }
  if minutes < 60 { return "\(minutes) min" }
  let hours = minutes / 60
  if hours < 24 { return minutes % 60 == 0 ? "\(hours) h" : "\(hours) h \(minutes % 60) min" }
  return hours % 24 == 0 ? "\(hours / 24) d" : "\(hours / 24) d \(hours % 24) h"
}
// Prices per 1M tokens: [input, cache read, cache write (5 min), output, cache write (1 h)].
struct PriceEntry: Equatable { var from: String; var rates: [Double] }
// A prompt over `above` tokens, cache reads and writes included, multiplies the input-side rates by `input` and the
// output rate by `output`. Each request is judged on its own prompt.
struct LongContext: Equatable { var above: Int; var input: Double; var output: Double }
// Fast mode multiplies every rate of the model by `fast`.
struct Modifiers: Equatable { var fast: Double = 1; var long: LongContext? = nil }
enum Pricing {
  // Standard API prices, checked against Anthropic's and OpenAI's pricing pages on 2026-11-05
  // (Fable 5.2 on 2026-11-10; GPT-6.2 and GPT-6.3 Astra on 2026-12-17; Opus 5.6 and Sonnet 5.6 on 2026-12-22).
  // gpt-5.3-codex-spark and gpt-5-codex are not on OpenAI's page; their rates come from third-party price lists. For
  // OpenAI models the fifth rate is unused: Codex logs report one kind of cache write.
  static let bundled: [String: [Double]] = [
    "gpt-6-astra": [10, 1, 12.5, 50, 20], "gpt-5.6-sol": [4, 0.4, 5, 20, 8], "gpt-5.6-terra": [2, 0.2, 2.5, 12, 4],
    "gpt-5.6-luna": [0.2, 0.02, 0.25, 1.2, 0.4], "claude-opus-5": [5, 0.5, 6.25, 25, 10],
    "claude-opus-4-8": [5, 0.5, 6.25, 25, 10], "claude-sonnet-5": [2, 0.2, 2.5, 10, 4],
    "claude-fable-5": [10, 1, 12.5, 50, 20], "claude-fable-5-1": [10, 0.25, 12.5, 50, 20],
    "claude-fable-5-2": [8, 0.2, 10, 40, 16],
    "claude-opus-5-6": [4, 0.2, 5, 20, 8], "claude-sonnet-5-6": [2, 0.1, 2.5, 10, 4],
    "claude-opus-5-5": [4, 0.2, 5, 20, 8], "claude-sonnet-5-5": [2, 0.1, 2.5, 10, 4],
    "claude-haiku-5-5": [0.1, 0.01, 0.125, 0.5, 0.2], "gpt-6-sol": [2, 0.2, 2.5, 10, 4],
    "gpt-6.3-astra": [8, 0.4, 10, 40, 20],
    "gpt-6.2-astra": [8, 0.4, 10, 40, 20], "gpt-6.2-sol": [2, 0.1, 2.5, 10, 5],
    "gpt-6.1-sol": [2, 0.1, 2.5, 10, 4], "gpt-6.1-terra": [1, 0.05, 1.25, 5, 2],
    "gpt-6-luna": [0.1, 0.01, 0.125, 0.5, 0.2],
    "gpt-5.5": [5, 0.5, 6.25, 30, 10], "gpt-5.3-codex-spark": [1.75, 0.175, 2.1875, 14, 3.5],
    "gpt-5-codex": [1.25, 0.125, 1.5625, 10, 2.5], "codex-auto-review": [0, 0, 0, 0, 0],
  ]
  // Fast mode: Fable 5.2 $16/$80, Opus 5.6 and 5.5 $8/$40, Opus 5 and 4.8 $10/$50; OpenAI's fast tier (priority in
  // Codex logs) doubles the GPT-6 and GPT-5.6 rates and charges 2.5x on gpt-5.5. Haiku 5.5 costs 5x for prompts over
  // 100K tokens, and OpenAI charges 2x input and 1.5x output for prompts over 272K.
  static let bundledModifiers: [String: Modifiers] = {
    let openAILong = LongContext(above: 272_000, input: 2, output: 1.5)
    var m: [String: Modifiers] = [
      "claude-fable-5-2": Modifiers(fast: 2), "claude-opus-5-6": Modifiers(fast: 2),
      "claude-opus-5-5": Modifiers(fast: 2), "claude-opus-5": Modifiers(fast: 2), "claude-opus-4-8": Modifiers(fast: 2),
      "claude-haiku-5-5": Modifiers(long: LongContext(above: 100_000, input: 5, output: 5)),
      "gpt-5.5": Modifiers(fast: 2.5, long: openAILong),
    ]
    for id in [
      "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-sol", "gpt-6.1-terra", "gpt-6-astra", "gpt-6-sol",
      "gpt-6-luna", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna",
    ] { m[id] = Modifiers(fast: 2, long: openAILong) }
    return m
  }()
  // US-only inference (inference_geo "us") multiplies every Claude rate; a web search costs $10 per 1,000.
  static let bundledUSOnly = 1.1
  static let bundledWebSearch = 0.01
  // ~/Library/Application Support/EJAJ/pricing.json adds or overrides models without a rebuild:
  //   {"gpt-7": [5, 0.5, 6.25, 30, 10],
  //    "claude-opus-5-5": [{"from": "2026-04-01", "rates": [4, 0.2, 5, 20, 8]}, {"from": "2027-01-01", "rates": [...]}],
  //    "claude-haiku-5-5": {"rates": [0.1, 0.01, 0.125, 0.5, 0.2], "longContext": {"above": 100000, "input": 5, "output": 5}},
  //    "claude-opus-5": {"fast": 2}, "usOnlyMultiplier": 1.1, "webSearch": 0.01}
  // A bare array applies to every date. Dated entries apply from their day on; the latest one not after the row wins,
  // and days before the first entry fall back to the bundled price. The object form also sets the fast multiplier
  // and the long-context premium ("longContext": null removes it). A model keeps its bundled modifiers otherwise.
  nonisolated(unsafe) private(set) static var table: [String: [PriceEntry]] = bundledTable
  nonisolated(unsafe) private(set) static var modifiers: [String: Modifiers] = bundledModifiers
  nonisolated(unsafe) private(set) static var usOnly = bundledUSOnly
  nonisolated(unsafe) private(set) static var webSearch = bundledWebSearch
  nonisolated(unsafe) private(set) static var fileError: String?
  // Goes up whenever a load changes the modifiers. The collector sorts requests into tiers by the long-context
  // thresholds, so it sorts them again when this changes.
  nonisolated(unsafe) private(set) static var revision = 0
  static var bundledTable: [String: [PriceEntry]] { bundled.mapValues { [PriceEntry(from: "", rates: $0)] } }
  static var fileURL: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("EJAJ/pricing.json")
  }
  static func load(_ url: URL = fileURL) {
    let before = modifiers
    table = bundledTable; modifiers = bundledModifiers; usOnly = bundledUSOnly; webSearch = bundledWebSearch
    fileError = nil
    defer { if modifiers != before { revision += 1 } }
    let data: Data
    do { data = try Data(contentsOf: url) }
    catch {
      if FileManager.default.fileExists(atPath: url.path) {
        fileError = "pricing.json could not be read: \(error.localizedDescription)"
      }
      return
    }
    guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      fileError = "pricing.json is not a JSON object of model → prices."; return
    }
    // Every broken entry is named, and the rest of the file still applies.
    var problems: [String] = []
    for (model, value) in raw.sorted(by: { $0.key < $1.key }) {
      switch model {
      case "usOnlyMultiplier":
        if let n = number(value), n > 0 { usOnly = n } else { problems.append("usOnlyMultiplier needs a number above 0.") }
      case "webSearch":
        if let n = number(value), n >= 0 { webSearch = n } else { problems.append("webSearch needs a price in USD.") }
      default:
        if let problem = apply(model, value) { problems.append(problem) }
      }
    }
    if !problems.isEmpty { fileError = "pricing.json: " + problems.joined(separator: " ") }
  }
  // Applies one model's entry, or says what is wrong with it and leaves the model as it was.
  private static func apply(_ model: String, _ value: Any) -> String? {
    guard let object = value as? [String: Any] else {
      guard let parsed = parseRates(value) else {
        return value is [[String: Any]] ? "invalid entry for \(model)." : "\(model) needs 5 prices or a list of {from, rates}."
      }
      setRates(model, parsed); return nil
    }
    var m = modifiers[model] ?? Modifiers()
    var valid = Set(object.keys).isSubset(of: ["rates", "fast", "longContext"])
    if let f = object["fast"] { if let n = number(f), n > 0 { m.fast = n } else { valid = false } }
    if let l = object["longContext"] {
      if l is NSNull {
        m.long = nil
      } else if let o = l as? [String: Any], Set(o.keys).isSubset(of: ["above", "input", "output"]),
        let above = number(o["above"]), above >= 1, above < 1e9, let i = number(o["input"]), i > 0,
        let out = number(o["output"]), out > 0
      {
        m.long = LongContext(above: Int(above), input: i, output: out)
      } else {
        valid = false
      }
    }
    var rates: (entries: [PriceEntry], dated: Bool)?
    if let r = object["rates"] { rates = parseRates(r); if rates == nil { valid = false } }
    guard valid else { return "invalid entry for \(model)." }
    modifiers[model] = m
    if let rates { setRates(model, rates) }
    return nil
  }
  // A JSON number that is not true or false.
  private static func number(_ value: Any?) -> Double? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
    return n.doubleValue
  }
  // Five prices, none negative.
  private static func fiveRates(_ value: Any?) -> [Double]? {
    guard let list = value as? [Any], list.count == 5 else { return nil }
    let rates = list.compactMap { number($0) }.filter { $0 >= 0 }
    return rates.count == 5 ? rates : nil
  }
  // Five rates for every date, or dated entries added after the bundled price.
  private static func parseRates(_ value: Any) -> (entries: [PriceEntry], dated: Bool)? {
    if let rates = fiveRates(value) { return ([PriceEntry(from: "", rates: rates)], false) }
    guard let list = value as? [[String: Any]], !list.isEmpty else { return nil }
    let entries = list.compactMap { e -> PriceEntry? in
      guard let from = e["from"] as? String, dayFormatter.date(from: from) != nil, let rates = fiveRates(e["rates"])
      else { return nil }
      return PriceEntry(from: from, rates: rates)
    }
    return entries.count == list.count ? (entries.sorted { $0.from < $1.from }, true) : nil
  }
  private static func setRates(_ model: String, _ parsed: (entries: [PriceEntry], dated: Bool)) {
    table[model] = parsed.dated ? (table[model] ?? []) + parsed.entries : parsed.entries
  }
  static func rates(_ model: String, on date: String) -> [Double]? {
    table[model]?.last { $0.from <= date }?.rates
  }
  static func isLong(_ model: String, prompt: Int) -> Bool {
    modifiers[model]?.long.map { prompt > $0.above } ?? false
  }
  // What a row's tier does to its input-side and output rates.
  static func multipliers(_ model: String, tier: String?) -> (input: Double, output: Double) {
    guard let tier else { return (1, 1) }
    let m = modifiers[model] ?? Modifiers()
    var input = 1.0, output = 1.0
    for flag in tier.split(separator: "+") {
      switch flag {
      case "fast": input *= m.fast; output *= m.fast
      case "long": if let l = m.long { input *= l.input; output *= l.output }
      case "us": input *= usOnly; output *= usOnly
      default: break
      }
    }
    return (input, output)
  }
  // What Edit prices writes the first time: every bundled model with its modifiers, and the two flat prices.
  static func seedJSON() -> Data {
    var object: [String: Any] = ["usOnlyMultiplier": bundledUSOnly, "webSearch": bundledWebSearch]
    for (model, rates) in bundled {
      guard let m = bundledModifiers[model] else { object[model] = rates; continue }
      var entry: [String: Any] = ["rates": rates]
      if m.fast != 1 { entry["fast"] = m.fast }
      if let l = m.long { entry["longContext"] = ["above": l.above, "input": l.input, "output": l.output] }
      object[model] = entry
    }
    return (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])) ?? Data()
  }
}
func compact(_ n: Int) -> String {
  if n >= 1_000_000_000 { return String(format: "%.2f B", Double(n) / 1_000_000_000) };
  if n >= 1_000_000 { return String(format: "%.1f M", Double(n) / 1_000_000) };
  if n >= 1000 { return String(format: "%.1f k", Double(n) / 1000) }; return String(n)
}
func dollars(_ n: Double) -> String {
  let f = NumberFormatter(); f.numberStyle = .currency; f.currencyCode = "USD"; f.locale = Locale(identifier: "en_US");
  f.maximumFractionDigits = 2; return f.string(from: NSNumber(value: n)) ?? "$0"
}
// Display names. The provider dot already says Claude or Codex, so "claude-" is dropped:
// claude-opus-5-5 → Opus 5.5, gpt-5.6-sol → GPT-5.6 Sol, gpt-5.3-codex-spark → GPT-5.3 Codex Spark.
// A single-digit pair is a version; longer numbers (dates) are left alone.
let modelDisplayNames: [String: String] = ["codex-auto-review": "Codex Auto Review", "unknown": "Unknown model"]
func modelName(_ s: String) -> String {
  if let name = modelDisplayNames[s] { return name }
  var id = s
  if id.hasPrefix("claude-") { id.removeFirst("claude-".count) }
  id = id.replacingOccurrences(of: "(?<!\\d)(\\d)-(\\d)(?!\\d)", with: "$1.$2", options: .regularExpression)
  var words = id.split(separator: "-").map(String.init)
  if words.first == "gpt" {
    words[0] = "GPT"
    if words.count > 1, words[1].first?.isNumber == true { words[0] = "GPT-" + words[1]; words.remove(at: 1) }
  }
  return words.map { w in w.first?.isNumber == true ? w : w.prefix(1).uppercased() + w.dropFirst() }
    .joined(separator: " ")
}
var bratislava: Calendar {
  var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Bratislava")!; return cal
}
// Reads a log timestamp of the form 2026-12-02T06:33:50.123Z, with or without the fraction. Both tools write every
// record that way, and ISO8601DateFormatter, which reloads its locale data on each parse, took two thirds of a
// refresh. nil for any other form, including a valid one with an offset, so the caller can hand it to the formatter.
func utcTimestamp(_ text: String) -> Date? {
  var text = text
  return text.withUTF8 { b -> Date? in
    let n = b.count
    guard n >= 20, b[4] == 45, b[7] == 45, b[10] == 84, b[13] == 58, b[16] == 58, b[n - 1] == 90 else { return nil }
    func number(_ from: Int, _ to: Int) -> Int? {
      var value = 0
      for i in from..<to {
        let digit = Int(b[i]) - 48; guard (0...9).contains(digit) else { return nil }; value = value * 10 + digit
      }
      return value
    }
    guard let y = number(0, 4), let mo = number(5, 7), let d = number(8, 10), let h = number(11, 13),
      let mi = number(14, 16), let s = number(17, 19), y >= 1, (1...12).contains(mo), h < 24, mi < 60, s < 60
    else { return nil }
    let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
    guard d >= 1, d <= [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mo - 1] else { return nil }
    var fraction = 0.0
    if n > 20 {
      guard b[19] == 46, n > 21 else { return nil }
      var digits = 0, scale = 1.0
      for i in 20..<(n - 1) {
        let digit = Int(b[i]) - 48; guard (0...9).contains(digit) else { return nil }
        // Microseconds at most: a 7th digit of nines would round up to the next second in a Double.
        if scale < 1e6 { digits = digits * 10 + digit; scale *= 10 }
      }
      fraction = Double(digits) / scale
    }
    // Days from 1970-01-01 in the proleptic Gregorian calendar (Howard Hinnant's days_from_civil).
    let yy = mo <= 2 ? y - 1 : y, era = yy / 400, yoe = yy - era * 400
    let doy = (153 * (mo > 2 ? mo - 3 : mo + 9) + 2) / 5 + d - 1, doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    let days = era * 146_097 + doe - 719_468
    return Date(timeIntervalSince1970: Double(days * 86_400 + h * 3_600 + mi * 60 + s) + fraction)
  }
}
let dayFormatter: DateFormatter = {
  let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX");
  f.timeZone = TimeZone(identifier: "Europe/Bratislava"); return f
}()

// Days the history can be counted from, besides the first record: each day of use that follows at least
// `minIdle` days without any. Count from in the gear menu offers them, so a lone test session months before
// regular use doesn't stretch All time.
struct Restart: Equatable { var day: String; var idle: Int }
func restarts(_ rows: [UsageRow], minIdle: Int = 30) -> [Restart] {
  let days = Set(rows.map(\.date)).sorted()
  return zip(days, days.dropFirst()).compactMap { before, day in
    guard let a = dayFormatter.date(from: before), let b = dayFormatter.date(from: day),
      let gap = bratislava.dateComponents([.day], from: a, to: b).day, gap - 1 >= minIdle
    else { return nil }
    return Restart(day: day, idle: gap - 1)
  }
}
// The rows from `day` on. nil keeps them all.
func counted(_ rows: [UsageRow], from day: String?) -> [UsageRow] {
  guard let day else { return rows }; return rows.filter { $0.date >= day }
}

// A calendar day's API cost against the same weekday in the 12 weeks before it. When that weekday has no
// history yet, the 30 days before it are used. Days without any cost are left out of the average.
struct DayAverage {
  var cost: Double; var average: Double; var days: Int
  var weekday: String?  // nil when the 30-day average is used
  var ratio: Double { cost / average }
  var difference: Double { cost - average }
  var percent: Int { Int(((ratio - 1) * 100).rounded()) }
  var level: String { averageLevel(ratio) }
  var basis: String { weekday.map { "average \($0)" } ?? "30-day average" }
}
func averageLevel(_ ratio: Double) -> String {
  switch ratio {
  case 1.5...: return "Way above average"
  case 1.1...: return "Above average"
  case 0.9...: return "Average"
  case 0.5...: return "Below average"
  default: return "Way below average"
  }
}
// The Monday–Sunday week of a calendar day against the 12 weeks before it. A week still running is compared
// with the same days of the earlier weeks (Mon–Wed against Mon–Wed). Weeks without any cost are left out.
struct WeekAverage {
  var monday: String; var cost: Double; var average: Double; var fullAverage: Double; var weeks: Int
  var days: Int  // 7 for a finished week, fewer while it is running
  var ratio: Double { cost / average }
  var difference: Double { cost - average }
  var percent: Int { Int(((ratio - 1) * 100).rounded()) }
  var level: String { averageLevel(ratio) }
  var span: String {
    let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    return days == 7 ? "week" : days == 1 ? "Mon" : "Mon–" + names[days - 1]
  }
}
func weekAverage(_ costByDay: [String: Double], on date: String, today: String) -> WeekAverage? {
  guard let day = dayFormatter.date(from: date), let now = dayFormatter.date(from: today) else { return nil }
  let cal = bratislava
  let monday = cal.date(byAdding: .day, value: -((cal.component(.weekday, from: day) + 5) % 7), to: day)!
  guard monday <= now else { return nil }
  let elapsed = cal.dateComponents([.day], from: monday, to: now).day! + 1
  let days = min(7, elapsed)
  func sum(_ start: Date, _ count: Int) -> Double {
    (0..<count).reduce(0) { $0 + (costByDay[dayFormatter.string(from: cal.date(byAdding: .day, value: $1, to: start)!)] ?? 0) }
  }
  var partial: [Double] = [], full: [Double] = []
  for i in 1...12 {
    let start = cal.date(byAdding: .day, value: -7 * i, to: monday)!
    let total = sum(start, 7)
    if total > 0 { full.append(total); partial.append(sum(start, days)) }
  }
  let average = partial.reduce(0, +) / Double(max(partial.count, 1))
  guard !full.isEmpty, average > 0 else { return nil }
  return WeekAverage(
    monday: dayFormatter.string(from: monday), cost: sum(monday, days), average: average,
    fullAverage: full.reduce(0, +) / Double(full.count), weeks: full.count, days: days)
}
func dayAverage(_ costByDay: [String: Double], on date: String) -> DayAverage? {
  guard let day = dayFormatter.date(from: date) else { return nil }
  let cal = bratislava, weekday = cal.component(.weekday, from: day)
  func before(_ days: Int) -> String { dayFormatter.string(from: cal.date(byAdding: .day, value: -days, to: day)!) }
  let past = costByDay.filter { $0.key < date && $0.value > 0 }
  let sameDay = past.filter {
    $0.key >= before(84) && dayFormatter.date(from: $0.key).map { cal.component(.weekday, from: $0) } == weekday
  }.map(\.value)
  let base = sameDay.isEmpty ? past.filter { $0.key >= before(30) }.map(\.value) : sameDay
  guard !base.isEmpty else { return nil }
  let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
  return DayAverage(
    cost: costByDay[date] ?? 0, average: base.reduce(0, +) / Double(base.count), days: base.count,
    weekday: sameDay.isEmpty ? nil : names[weekday - 1])
}

// Codex compresses finished rollouts to .jsonl.zst. Decoded in chunks by the statically linked libzstd.
final class ZstdStream {
  struct Failure: Error {}
  private let handle: FileHandle; private let stream: OpaquePointer; private let output: UnsafeMutableRawPointer;
  private let capacity = ZSTD_DStreamOutSize()
  private var input = Data(); private var position = 0; private var ended = false; private var pending = 0
  init?(_ handle: FileHandle) {
    guard let s = ZSTD_createDStream() else { return nil }; self.handle = handle; stream = s;
    output = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16)
  }
  deinit { ZSTD_freeDStream(stream); output.deallocate() }
  // Next decoded chunk, empty at the end. Corrupt or truncated frames throw.
  func read() throws -> Data {
    while true {
      if position == input.count && !ended {
        input = try handle.read(upToCount: ZSTD_DStreamInSize()) ?? Data(); position = 0; ended = input.isEmpty
      }
      var out = ZSTD_outBuffer(dst: output, size: capacity, pos: 0); let before = position
      let code = input.withUnsafeBytes { raw -> Int in
        var inb = ZSTD_inBuffer(src: raw.baseAddress, size: raw.count, pos: position);
        let c = ZSTD_decompressStream(stream, &out, &inb); position = inb.pos; return c
      }
      guard ZSTD_isError(code) == 0 else { throw Failure() }
      // A call without progress only asks for the next frame header; 0 from the last real call means the frame is complete.
      if position > before || out.pos > 0 { pending = code }
      if out.pos > 0 { return Data(bytes: output, count: out.pos) }
      if ended { if pending != 0 { throw Failure() }; return Data() }
    }
  }
}

// Local token metadata only. Prompts and tool output never leave this reader.
// All collection state is protected by collectionLock.
final class Collector: @unchecked Sendable {
  private let collectionLock = NSLock()
  var groups: [String: UsageRow] = [:]; var seen = Set<String>(); var skipped = 0; var unreadable = 0
  // Per-hour rows for every day, for the calendar and the Today chart; a few thousand rows at most.
  var hourGroups: [String: UsageRow] = [:]
  // Per-session rows, keyed provider|session, with the session's first and last request and its latest folder.
  private struct SessionGroup { var rows: [String: UsageRow] = [:]; var start: Date; var end: Date; var cwd: String?; var cwdAt: Date? }
  private var sessionGroups: [String: SessionGroup] = [:]
  // The process environment, for CLAUDE_CONFIG_DIR and CODEX_HOME. Tests pass their own.
  let environment: [String: String]
  init(environment: [String: String] = ProcessInfo.processInfo.environment) { self.environment = environment }
  private struct FileStamp: Equatable { let size: UInt64; let modified: Date; let created: Date; let inode: UInt64 }
  private enum CodexRecord {
    case session(String), model(String)
    // The thread a subagent was spawned from, and when this log started.
    case parent(String, String)
    // A settings snapshot: whether the thread runs in OpenAI's fast tier ("priority" in the logs), and when.
    case fast(Bool, String)
    // The session this log belongs to (the root thread for a subagent) and its working folder.
    case meta(String, String?)
    case usage(String, [String: Int], [String: Int]?)
    // A reading of a Codex weekly limit: the percentage used, when the week resets and the limit's id (codex for
    // the plan's limit, codex_<name> for a model's own one).
    case weekly(Double, Date, String?)
  }
  private struct Message {
    let key: String; let ts: String; let model: String; let vals: [Int]; let score: Int
    // speed "fast", inference_geo "us" and the web searches the response ran.
    var fast: Bool; var us: Bool; var searches: Int
    // The Claude Code session (subagents carry their parent's) and the working folder of the request.
    var session: String?; var cwd: String?
  }
  // Claude Code names a session twice: the title the user set and the one it generated. The user's wins.
  private struct SessionTitle { var custom: String?; var ai: String? }
  static func tier(fast: Bool, long: Bool, us: Bool) -> String? {
    let flags = [fast ? "fast" : nil, long ? "long" : nil, us ? "us" : nil].compactMap { $0 }
    return flags.isEmpty ? nil : flags.joined(separator: "+")
  }
  // Where the agents keep their logs. Claude Code writes to ~/.claude, ~/.config/claude or CLAUDE_CONFIG_DIR, and
  // Codex to ~/.codex or CODEX_HOME, moving old sessions to archived_sessions. A folder reached twice through a link
  // is read once; records repeated across folders are deduplicated like any other.
  // claudeFolders are the session folders added in the gear menu, for apps that run Claude with their own config
  // folder (see claudeLogRoot).
  func roots(home: URL, claudeFolders: [String] = []) -> (codex: [URL], claude: [URL]) {
    func folder(_ key: String) -> [URL] {
      guard let path = environment[key], !path.isEmpty else { return [] }
      return [URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)]
    }
    func unique(_ urls: [URL]) -> [URL] {
      var seen = Set<String>()
      return urls.map(Collector.resolved).filter { seen.insert($0.path).inserted }
    }
    let codex = ([home.appendingPathComponent(".codex")] + folder("CODEX_HOME")).flatMap {
      [$0.appendingPathComponent("sessions"), $0.appendingPathComponent("archived_sessions")]
    }
    let claude = ([home.appendingPathComponent(".claude"), home.appendingPathComponent(".config/claude")]
      + folder("CLAUDE_CONFIG_DIR")).map { $0.appendingPathComponent("projects") }
    return (unique(codex), unique(claude + claudeFolders.filter { !$0.isEmpty }.map(Collector.claudeLogRoot)))
  }
  // realpath gives one spelling per folder (/var and /private/var included); a missing folder keeps its path.
  static func resolved(_ url: URL) -> URL {
    guard let resolved = realpath(url.path, nil) else { return url.standardizedFileURL }
    defer { free(resolved) }
    return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
  }
  // Where an added session folder keeps its logs. A Claude config folder (projects inside) is read through projects,
  // also when it is the hidden .claude of the folder picked. Any other folder is read whole.
  static func claudeLogRoot(_ path: String) -> URL {
    let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    for sub in ["projects", ".claude/projects"] {
      let candidate = url.appendingPathComponent(sub)
      var isDirectory: ObjCBool = false
      if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory), isDirectory.boolValue {
        return candidate
      }
    }
    return url
  }
  private struct FileRecords<T> {
    let stamp: FileStamp; let records: [T]; let skipped: Int; var titles: [String: SessionTitle] = [:]
  }
  private var codexCache: [String: FileRecords<CodexRecord>] = [:]
  private var claudeCache: [String: FileRecords<Message>] = [:]
  private(set) var filesRead = 0
  private var lastFiles: [String: FileStamp]?
  private var lastRevision = -1
  private var cachedDataset: Dataset?
  private(set) var scans = 0
  let plainISO = ISO8601DateFormatter()
  func timestamp(_ text: String) -> Date? { utcTimestamp(text) ?? isoDate(text) }
  // Bratislava is a whole number of hours off UTC, so every record in one UTC hour has the same local day and hour.
  // Kept across refreshes: a year of use is under 9,000 entries.
  private var localHours: [Int: (day: String, hour: Int)] = [:]
  private let localCalendar = bratislava
  func localHour(_ date: Date) -> (day: String, hour: Int) {
    let key = Int((date.timeIntervalSince1970 / 3_600).rounded(.down))
    if let known = localHours[key] { return known }
    let start = Date(timeIntervalSince1970: Double(key) * 3_600)
    let value = (day: dayFormatter.string(from: start), hour: localCalendar.component(.hour, from: start))
    localHours[key] = value; return value
  }
  func integer(_ o: [String: Any], _ key: String) -> Int { max(0, (o[key] as? NSNumber)?.intValue ?? 0) }
  func lines(_ url: URL, _ block: ([String: Any]) -> Void) {
    guard let h = try? FileHandle(forReadingFrom: url) else { unreadable += 1; return }; defer { try? h.close() }
    let read: () throws -> Data
    if Collector.compressed(url) {
      guard let z = ZstdStream(h) else { unreadable += 1; return }; read = z.read
    } else {
      read = { try h.read(upToCount: 65536) ?? Data() }
    }
    var buffer = Data()
    func consume(_ line: Data) {
      // Foundation JSON objects must be released per record, not after a gigabyte scan.
      autoreleasepool {
        guard !line.isEmpty else { return }
        if let value = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] {
          block(value)
        } else {
          skipped += 1
        }
      }
    }
    while true {
      let hasData: Bool = autoreleasepool {
        let part: Data
        do { part = try read() } catch { unreadable += 1; return false }
        guard !part.isEmpty else { return false }
        buffer.append(part)
        // Remove consumed bytes once per chunk, avoiding repeated buffer mutations.
        var start = buffer.startIndex
        while let end = buffer[start...].firstIndex(of: 10) {
          consume(buffer.subdata(in: start..<end)); start = end + 1
        }
        if start > buffer.startIndex { buffer.removeSubrange(buffer.startIndex..<start) }
        return true
      }
      if !hasData { break }
    }
    if !buffer.isEmpty { consume(buffer) }
  }
  static func compressed(_ url: URL) -> Bool { url.lastPathComponent.hasSuffix(".jsonl.zst") }
  func files(_ root: URL) -> [URL] {
    guard FileManager.default.fileExists(atPath: root.path) else { return [] };
    guard
      let e = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles],
        errorHandler: { _, _ in
          self.unreadable += 1; return true
        })
    else { unreadable += 1; return [] };
    return e.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" || Collector.compressed($0) }.sorted {
      $0.path < $1.path
    }
  }
  // Cache token metadata only, never prompts, attachments, or tool output.
  private func codexRecords(_ url: URL, stamp: FileStamp?) -> [CodexRecord] {
    if let cached = codexCache[url.path], cached.stamp == stamp { skipped += cached.skipped; return cached.records }
    filesRead += 1
    let beforeSkipped = skipped, beforeUnreadable = unreadable
    var records: [CodexRecord] = []
    var metaSeen = false
    var lastWeekly: (used: Double, reset: Date)?
    lines(url) { r in
      let type = r["type"] as? String ?? "", p = r["payload"] as? [String: Any] ?? [:]
      if type == "session_meta", let id = p["id"] as? String { records.append(.session(id)) }
      // Copied history repeats other threads' metadata; only the first session_meta describes this log.
      if type == "session_meta", !metaSeen {
        metaSeen = true
        if let parent = p["parent_thread_id"] as? String, !parent.isEmpty {
          records.append(.parent(parent, r["timestamp"] as? String ?? ""))
        }
        let root = (p["session_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? p["id"] as? String
        if let root { records.append(.meta(root, p["cwd"] as? String)) }
      }
      // Codex writes thread_settings_applied, a snapshot of the settings, before each turn. Older builds skip it
      // before the first turn. turn_context may carry the tier too.
      let tier =
        type == "turn_context"
        ? p["service_tier"] : (p["type"] as? String == "thread_settings_applied"
          ? (p["thread_settings"] as? [String: Any])?["service_tier"] : nil)
      if let tier = tier as? String {
        records.append(.fast(["fast", "priority"].contains(tier.lowercased()), r["timestamp"] as? String ?? ""))
      }
      if type == "turn_context" { records.append(.model(p["model"] as? String ?? "unknown")) }
      if type == "event_msg", p["type"] as? String == "token_count",
        let reading = Collector.codexWeekly(
          p["rate_limits"], at: r["timestamp"] as? String ?? "", date: { self.timestamp($0) })
      {
        if lastWeekly.map({ $0.used != reading.used || $0.reset != reading.reset }) ?? true {
          records.append(
            .weekly(reading.used, reading.reset, (p["rate_limits"] as? [String: Any])?["limit_id"] as? String))
        }
        lastWeekly = reading
      }
      guard type == "event_msg", p["type"] as? String == "token_count", let info = p["info"] as? [String: Any],
        let raw = info["total_token_usage"] as? [String: Any]
      else { return }
      let total = raw.mapValues { ($0 as? NSNumber)?.intValue ?? 0 }
      let last = (info["last_token_usage"] as? [String: Any])?.mapValues { ($0 as? NSNumber)?.intValue ?? 0 }
      records.append(.usage(r["timestamp"] as? String ?? "", total, last))
    }
    if let stamp, beforeUnreadable == unreadable {
      codexCache[url.path] = FileRecords(stamp: stamp, records: records, skipped: skipped - beforeSkipped)
    } else {
      codexCache.removeValue(forKey: url.path)
    }
    return records
  }
  // The weekly window of a token_count's rate_limits: the entry, primary or secondary, whose window is 7 days. Its
  // reset is resets_at (seconds since 1970), or resets_in_seconds after the record. nil without a weekly window
  // (a plan with a 30-day one), at 0 % (before a window's first use Codex gives a reset a week from the moment it
  // is asked, which names a window that never started), and for a reset that isn't within a week after the record.
  static func codexWeekly(_ limits: Any?, at ts: String, date: (String) -> Date?) -> (used: Double, reset: Date)? {
    guard let limits = limits as? [String: Any], let now = date(ts) else { return nil }
    for key in ["secondary", "primary"] {
      guard let w = limits[key] as? [String: Any], (w["window_minutes"] as? NSNumber)?.intValue == 10_080,
        let used = (w["used_percent"] as? NSNumber)?.doubleValue, used > 0
      else { continue }
      let reset =
        (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        ?? (w["resets_in_seconds"] as? NSNumber).map { now.addingTimeInterval($0.doubleValue) }
      guard let reset, reset > now, reset.timeIntervalSince(now) <= 604_800 + 3_600 else { continue }
      return (used, reset)
    }
    return nil
  }
  // The tier each Codex log starts in. A log with its own snapshots starts in the first one: older builds write
  // none before the first turn, and turns 1 and 2 nearly always share a tier. A subagent without snapshots runs in
  // its parent's tier when it was spawned; before the parent's first snapshot that is the parent's start tier.
  // Anything else starts in the standard tier.
  private static func startTiers(_ logs: [[CodexRecord]], date: (String) -> Date?) -> [Bool] {
    struct Log {
      var thread: String?; var parent: String?; var spawned: Date?; var snapshots: [(at: Date?, fast: Bool)] = []
    }
    let parsed = logs.map { records -> Log in
      var log = Log()
      for record in records {
        switch record {
        case .session(let id): if log.thread == nil { log.thread = id }
        case .parent(let id, let ts): log.parent = id; log.spawned = date(ts)
        case .fast(let value, let ts): log.snapshots.append((date(ts), value))
        default: break
        }
      }
      return log
    }
    // A rollout being compressed exists twice; either copy describes the thread.
    var byThread: [String: Log] = [:]
    for log in parsed {
      if let t = log.thread, byThread[t]?.snapshots.isEmpty ?? true { byThread[t] = log }
    }
    func tier(_ thread: String, at time: Date?, depth: Int) -> Bool? {
      guard depth < 8, let log = byThread[thread] else { return nil }
      if let first = log.snapshots.first {
        guard let time else { return first.fast }
        return log.snapshots.last { ($0.at ?? .distantPast) <= time }?.fast ?? first.fast
      }
      return log.parent.flatMap { tier($0, at: time ?? log.spawned, depth: depth + 1) }
    }
    return parsed.map { log in
      log.snapshots.first?.fast ?? log.parent.flatMap { tier($0, at: log.spawned, depth: 1) } ?? false
    }
  }
  private func claudeRecords(_ url: URL, stamp: FileStamp?) -> (
    records: [Message], titles: [String: SessionTitle]
  ) {
    if let cached = claudeCache[url.path], cached.stamp == stamp {
      skipped += cached.skipped; return (cached.records, cached.titles)
    }
    filesRead += 1
    let beforeSkipped = skipped, beforeUnreadable = unreadable
    var records: [Message] = []; var titles: [String: SessionTitle] = [:]
    lines(url) { r in
      if let type = r["type"] as? String, type == "custom-title" || type == "ai-title", let sid = r["sessionId"] as? String {
        var t = titles[sid] ?? SessionTitle()
        if let v = r["customTitle"] as? String, !v.isEmpty { t.custom = v }
        if let v = r["aiTitle"] as? String, !v.isEmpty { t.ai = v }
        titles[sid] = t; return
      }
      guard let m = r["message"] as? [String: Any], let u = m["usage"] as? [String: Any],
        let model = m["model"] as? String, model != "<synthetic>", let id = m["id"] as? String ?? r["uuid"] as? String
      else { return }
      let key = (r["requestId"] as? String ?? "") + "|" + id, creation = u["cache_creation"] as? [String: Any] ?? [:]
      let w1 = self.integer(creation, "ephemeral_1h_input_tokens")
      let vals = [
        self.integer(u, "input_tokens"), self.integer(u, "cache_read_input_tokens"),
        max(0, self.integer(u, "cache_creation_input_tokens") - w1), w1, self.integer(u, "output_tokens"),
      ]
      let score = u.values.compactMap { ($0 as? NSNumber)?.intValue }.reduce(0, +)
      records.append(
        Message(
          key: key, ts: r["timestamp"] as? String ?? "", model: model, vals: vals, score: score,
          fast: u["speed"] as? String == "fast", us: u["inference_geo"] as? String == "us",
          searches: self.integer(u["server_tool_use"] as? [String: Any] ?? [:], "web_search_requests"),
          session: r["sessionId"] as? String, cwd: r["cwd"] as? String))
    }
    if let stamp, beforeUnreadable == unreadable {
      claudeCache[url.path] = FileRecords(
        stamp: stamp, records: records, skipped: skipped - beforeSkipped, titles: titles)
    } else {
      claudeCache.removeValue(forKey: url.path)
    }
    return (records, titles)
  }
  // Codex keeps thread names in session_index.jsonl next to sessions/, one line per rename; the last one wins.
  private func codexTitles(_ files: [URL]) -> [String: String] {
    var titles: [String: String] = [:]
    for url in files {
      guard let data = try? Data(contentsOf: url) else { continue }
      for line in data.split(separator: 10) {
        guard let r = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let id = r["id"] as? String,
          let name = r["thread_name"] as? String, !name.isEmpty
        else { continue }
        titles[id] = name
      }
    }
    return titles
  }
  func add(
    _ ts: String, _ provider: String, _ model: String, _ source: String, _ vals: [Int], tier: String? = nil,
    searches: Int = 0, session: String? = nil, cwd: String? = nil
  ) {
    guard ts.count >= 10 else { skipped += 1; return }
    guard let d = timestamp(ts) else { skipped += 1; return }; let (day, hour) = localHour(d)
    func count(_ row: inout UsageRow) {
      row.input += max(0, vals[0]); row.cached += max(0, vals[1]); row.write += max(0, vals[2])
      row.write1h += max(0, vals[3]); row.output += max(0, vals[4]); row.requests += 1
      if searches > 0 { row.searches = (row.searches ?? 0) + searches }
    }
    var r = UsageRow(date: day, provider: provider, model: model, source: source, tier: tier)
    r = groups[r.id] ?? r; count(&r); groups[r.id] = r
    var h = UsageRow(
      date: day, provider: provider, model: model, source: source, hour: hour, tier: tier)
    h = hourGroups[h.id] ?? h; count(&h); hourGroups[h.id] = h
    guard let session, !session.isEmpty else { return }
    let key = provider + "|" + session
    var g = sessionGroups[key] ?? SessionGroup(start: d, end: d)
    g.start = min(g.start, d); g.end = max(g.end, d)
    if let cwd, !cwd.isEmpty, g.cwdAt.map({ d >= $0 }) ?? true { g.cwd = cwd; g.cwdAt = d }
    var s = UsageRow(date: day, provider: provider, model: model, source: source, tier: tier)
    s = g.rows[s.id] ?? s; count(&s); g.rows[s.id] = s
    sessionGroups[key] = g
  }
  func collect(home: URL = FileManager.default.homeDirectoryForCurrentUser, claudeFolders: [String] = []) -> Dataset {
    collectionLock.lock(); defer { collectionLock.unlock() }
    return autoreleasepool { collectSnapshot(home: home, claudeFolders: claudeFolders) }
  }
  private func collectSnapshot(home: URL, claudeFolders: [String]) -> Dataset {
    groups.removeAll(); seen.removeAll(); hourGroups.removeAll(); sessionGroups.removeAll(); skipped = 0
    unreadable = 0
    // Retain only the small aggregate snapshot between refreshes.
    defer {
      groups.removeAll(keepingCapacity: false); seen.removeAll(keepingCapacity: false)
      hourGroups.removeAll(keepingCapacity: false); sessionGroups.removeAll(keepingCapacity: false)
    }
    let folders = roots(home: home, claudeFolders: claudeFolders)
    let claudeByRoot = folders.claude.map { ($0.path, files($0)) }
    let codexFiles = folders.codex.flatMap(files), claudeFiles = claudeByRoot.flatMap { $0.1 }
    var folderLogs: [String: Int] = [:]
    for path in claudeFolders where !path.isEmpty {
      let root = Collector.resolved(Collector.claudeLogRoot(path)).path
      if FileManager.default.fileExists(atPath: root) {
        folderLogs[path] = claudeByRoot.first { $0.0 == root }?.1.count ?? 0
      }
    }
    // A renamed Codex thread changes only the index, so it counts as a changed file too.
    var indexPaths = Set<String>()
    let indexFiles = folders.codex.map { $0.deletingLastPathComponent().appendingPathComponent("session_index.jsonl") }
      .filter { FileManager.default.fileExists(atPath: $0.path) && indexPaths.insert($0.path).inserted }
    var stamps: [String: FileStamp] = [:]
    for url in codexFiles + claudeFiles + indexFiles {
      if let a = try? FileManager.default.attributesOfItem(atPath: url.path),
        let size = a[.size] as? NSNumber, let modified = a[.modificationDate] as? Date,
        let created = a[.creationDate] as? Date, let inode = a[.systemFileNumber] as? NSNumber
      {
        stamps[url.path] = FileStamp(
          size: size.uint64Value, modified: modified, created: created, inode: inode.uint64Value)
      } else {
        unreadable += 1
      }
    }
    let revision = Pricing.revision
    if unreadable == 0, stamps == lastFiles, revision == lastRevision, var value = cachedDataset {
      value.updatedAt = plainISO.string(from: Date()); value.folderLogs = folderLogs; return value
    }
    scans += 1
    codexCache = codexCache.filter { stamps[$0.key] != nil }
    claudeCache = claudeCache.filter { stamps[$0.key] != nil }
    let codexLogs = codexFiles.map { ($0, codexRecords($0, stamp: stamps[$0.path])) }
    let startTier = Collector.startTiers(
      codexLogs.map { $0.1 }, date: { self.timestamp($0) })
    var codexPeaks: [WeekPeak] = []
    for (index, (path, records)) in codexLogs.enumerated() {
      // While Codex compresses, a rollout exists as .jsonl and .jsonl.zst; both must name the same session.
      var prev: [String: Int] = [:]; var model: String?; var fast = startTier[index]
      var session: String?; var cwd: String?
      var sid = Collector.compressed(path) ? String(path.lastPathComponent.dropLast(4)) : path.lastPathComponent
      // The first token_count can precede the first turn_context; hold those until the model is known.
      var pending: [(ts: String, vals: [Int], prompt: Int, fast: Bool)] = []
      func usage(_ ts: String, _ name: String, _ vals: [Int], prompt: Int, fast: Bool) {
        add(
          ts, "gpt", name, "Codex", vals,
          tier: Collector.tier(fast: fast, long: Pricing.isLong(name, prompt: prompt), us: false),
          session: session ?? sid, cwd: cwd)
      }
      func flush(_ name: String) {
        for p in pending { usage(p.ts, name, p.vals, prompt: p.prompt, fast: p.fast) }; pending = []
      }
      // Weekly readings wait for the model too: Spark's sessions log Spark's limit under the plan's id.
      var pendingWeekly: [(used: Double, reset: Date, limit: String?)] = []
      func weekly(_ used: Double, _ reset: Date, _ limit: String?, model: String) {
        // Only the plan's limit. A model with its own limit (Spark, codex_bengalfox) logs that one, and in its own
        // sessions under the plan's id.
        guard limit ?? "codex" == "codex", !hasOwnCodexLimit(model) else { return }
        codexPeaks = addWeekPeak(codexPeaks, used: used, reset: reset)
      }
      defer {
        flush("unknown")
        for w in pendingWeekly { weekly(w.used, w.reset, w.limit, model: "unknown") }
      }
      for record in records {
        switch record {
        case .session(let id): sid = id
        case .model(let name):
          model = name; flush(name)
          for w in pendingWeekly { weekly(w.used, w.reset, w.limit, model: name) }
          pendingWeekly = []
        case .parent: break
        case .meta(let root, let folder): session = root; cwd = folder
        case .fast(let value, _): fast = value
        case .weekly(let used, let reset, let limit):
          if let model { weekly(used, reset, limit, model: model) } else { pendingWeekly.append((used, reset, limit)) }
        case .usage(let ts, let t, let last):
          let signature = t.keys.sorted().map { "\($0):\(t[$0]!)" }.joined(separator: ","), key = sid + ts + signature
          guard !seen.contains(key) else { prev = t; continue }; seen.insert(key); guard t != prev else { continue }
          var delta = t.mapValues { _ in 0 }; for (k, v) in t { delta[k] = max(0, v - (prev[k] ?? 0)) }
          if prev.isEmpty || t.contains(where: { $0.value < (prev[$0.key] ?? 0) }) { if let last { delta = last } };
          prev = t
          guard delta.values.contains(where: { $0 > 0 }) else { continue }
          let inp = delta["input_tokens"] ?? 0, cache = delta["cached_input_tokens"] ?? 0,
            write = delta["cache_write_input_tokens"] ?? 0
          let vals = [inp - cache - write, cache, write, 0, delta["output_tokens"] ?? 0]
          // The last request's own prompt decides the long-context price; a delta can span several requests.
          let prompt = last?["input_tokens"] ?? inp
          if let model {
            usage(ts, model, vals, prompt: prompt, fast: fast)
          } else {
            pending.append((ts, vals, prompt, fast))
          }
        }
      }
    }
    var messages: [String: Message] = [:]
    var claudeTitles: [String: SessionTitle] = [:]
    for path in claudeFiles {
      let file = claudeRecords(path, stamp: stamps[path.path])
      for (sid, t) in file.titles {
        var title = claudeTitles[sid] ?? SessionTitle()
        title.custom = t.custom ?? title.custom; title.ai = t.ai ?? title.ai; claudeTitles[sid] = title
      }
      for message in file.records {
        guard let old = messages[message.key] else { messages[message.key] = message; continue }
        // The fullest copy of a streamed response wins; its modifiers and searches hold for every copy.
        var m = message.score >= old.score ? message : old
        m.fast = old.fast || message.fast; m.us = old.us || message.us
        m.searches = max(old.searches, message.searches)
        m.session = m.session ?? old.session ?? message.session; m.cwd = m.cwd ?? old.cwd ?? message.cwd
        messages[message.key] = m
      }
    }
    for m in messages.values {
      let prompt = m.vals[0] + m.vals[1] + m.vals[2] + m.vals[3]
      add(
        m.ts, "claude", m.model, "Claude Code", m.vals,
        tier: Collector.tier(fast: m.fast, long: Pricing.isLong(m.model, prompt: prompt), us: m.us),
        searches: m.searches, session: m.session, cwd: m.cwd)
    }
    let titles = codexTitles(indexFiles)
    var projects: [String: ProjectRef] = [:]
    func project(_ cwd: String?) -> ProjectRef {
      let key = cwd ?? ""
      if let p = projects[key] { return p }
      let p = projectOf(cwd: cwd, home: home.path) {
        FileManager.default.fileExists(atPath: ($0 as NSString).appendingPathComponent(".git"))
      }
      projects[key] = p; return p
    }
    var sessions: [SessionUsage] = []
    for (key, g) in sessionGroups {
      let provider = String(key.prefix { $0 != "|" })
      let id = String(key.dropFirst(provider.count + 1))
      let ref: ProjectRef = project(g.cwd)
      var title: String? = titles[id]
      if provider == "claude" { title = claudeTitles[id]?.custom ?? claudeTitles[id]?.ai }
      let rows: [UsageRow] = g.rows.values.sorted { (a: UsageRow, b: UsageRow) -> Bool in a.id < b.id }
      sessions.append(
        SessionUsage(
          provider: provider, session: id, project: ref.name, folder: ref.folder, title: title, start: g.start,
          end: g.end, rows: rows))
    }
    sessions.sort { (a: SessionUsage, b: SessionUsage) -> Bool in a.start == b.start ? a.id < b.id : a.start < b.start }
    let result = Dataset(
      updatedAt: plainISO.string(from: Date()), rows: groups.values.sorted { $0.id < $1.id }, skipped: skipped,
      unreadable: unreadable, hourly: hourGroups.values.sorted { $0.id < $1.id }, sessions: sessions,
      folderLogs: folderLogs, codexWeekPeaks: codexPeaks)
    // Retry unreadable files next time; a growing log may finish its last record later.
    lastFiles = unreadable == 0 ? stamps : nil; lastRevision = revision; cachedDataset = result
    return result
  }
}

// A session folder this broad would have every refresh walk a large part of the disk: the root, the home folder or
// any folder above it, a volume root, the system folders and the big folders of the home Library.
func tooBroadForSessions(_ path: String, home: String) -> Bool {
  let p = ((path as NSString).expandingTildeInPath as NSString).standardizingPath
  let h = (home as NSString).standardizingPath
  if p == "/" || h == p || h.hasPrefix(p + "/") { return true }
  let parts = p.split(separator: "/")
  if parts.count == 2 && parts[0] == "Volumes" { return true }
  let system = ["/Volumes", "/System", "/Library", "/Applications", "/usr", "/private", "/opt", "/Users"]
  let library = ["Library", "Library/Application Support", "Library/Containers", "Library/Group Containers"]
  return system.contains(p) || library.map { h + "/" + $0 }.contains(p)
}
// A typed or picked session folder as it is saved: ~ expanded, no trailing slash, no . or .. parts.
func normalizedFolder(_ path: String) -> String {
  ((path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath as NSString)
    .standardizingPath
}
// Why a session folder can't be added, or nil when it can. The path is a normalized one.
func sessionFolderProblem(_ path: String, home: String, added: [String]) -> String? {
  if path.isEmpty { return "Type the folder's path, for example ~/Library/Application Support/ChatCut." }
  guard path.hasPrefix("/") else { return "Type the whole path, starting with / or ~." }
  var isDirectory: ObjCBool = false
  guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return "No such folder." }
  guard isDirectory.boolValue else { return "That is a file. Type the folder it is in." }
  if tooBroadForSessions(path, home: home) {
    return "That folder is too big to read every 30 seconds. Pick the one the app keeps its sessions in."
  }
  if added.contains(path) { return "That folder is already added." }
  return nil
}
// A folder with Claude Code sessions that EJAJ doesn't read yet, for the Add session folder sheet.
struct FoundFolder: Equatable, Identifiable { var path: String; var logs: Int; var id: String { path } }
// Looks for Claude config folders (projects/<project>/<session>.jsonl) where apps keep them. In the hidden folders of
// the home folder it looks in each folder and the folders inside it. In ~/.config and ~/Library/Application Support
// it never lists an app's folder: macOS guards some of them (Chrome's, for one) and listing one asks the user for
// access to that app's data. It only checks whether a projects folder exists in the app's folder or under the names
// apps give a Claude config (.claude, claude, claude-code and so on); that check asks nothing. A folder counts when
// one of its logs has a Claude Code sessionId. Folders in skip (resolved, like Collector.resolved) are left out.
func findSessionFolders(home: URL, skip: Set<String>) -> [FoundFolder] {
  let fm = FileManager.default
  var found: [FoundFolder] = []
  func subfolders(_ url: URL, hidden: Bool) -> [URL] {
    let items = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey]))
      ?? []
    return items.filter { item in
      let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
      let name = item.lastPathComponent
      return values?.isDirectory == true && values?.isPackage != true && name.hasPrefix(".") == hidden
        && ![".Trash", ".git", ".cache", ".npm", ".cargo", ".rustup", ".gradle", ".m2", ".docker"].contains(name)
    }.sorted { $0.path < $1.path }
  }
  func check(_ folder: URL) {
    let projects = folder.appendingPathComponent("projects")
    var isDirectory: ObjCBool = false
    guard fm.fileExists(atPath: projects.path, isDirectory: &isDirectory), isDirectory.boolValue,
      !skip.contains(Collector.resolved(projects).path), !found.contains(where: { $0.path == folder.path })
    else { return }
    let logs = (fm.enumerator(at: projects, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])?
      .compactMap { $0 as? URL } ?? []).filter { $0.pathExtension == "jsonl" }
    guard !logs.isEmpty, logs.prefix(5).contains(where: claudeLog) else { return }
    found.append(FoundFolder(path: folder.path, logs: logs.count))
  }
  for dot in subfolders(home, hidden: true) where dot.lastPathComponent != ".config" {
    check(dot)
    for sub in subfolders(dot, hidden: false) + subfolders(dot, hidden: true) { check(sub) }
  }
  let names = ["", ".claude", "claude", "Claude", ".claude-code", "claude-code", "claude-config", "agent", ".agent"]
  for top in ["Library/Application Support", ".config"] {
    for app in subfolders(home.appendingPathComponent(top), hidden: false)
    where !app.lastPathComponent.hasPrefix("com.apple.") {
      for name in names { check(name.isEmpty ? app : app.appendingPathComponent(name)) }
    }
  }
  return found
}
// Whether a .jsonl file is a Claude Code session log: its first 64 KB carry a sessionId.
func claudeLog(_ url: URL) -> Bool {
  guard let h = try? FileHandle(forReadingFrom: url) else { return false }
  defer { try? h.close() }
  guard let data = try? h.read(upToCount: 65536) else { return false }
  return data.range(of: Data("\"sessionId\"".utf8)) != nil
}
func exact(_ value: Int) -> String { value.formatted(.number.locale(Locale(identifier: "en_US"))) }
struct ExchangeRate: Codable {
  let usdPerEUR: Double
  let date: String
  static let bundled = ExchangeRate(usdPerEUR: 1.1539, date: "2026-09-15")
  func convert(_ usd: Double, currency: String) -> Double { currency == "EUR" ? usd / usdPerEUR : usd }
  static func parse(_ data: Data) -> ExchangeRate? {
    final class Reader: NSObject, XMLParserDelegate {
      var day: String?; var rate: Double?
      func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String]
      ) {
        if let date = attributes["time"] { day = date }
        if attributes["currency"] == "USD", let raw = attributes["rate"] { rate = Double(raw) }
      }
    }
    let reader = Reader(), parser = XMLParser(data: data); parser.delegate = reader
    guard parser.parse(), let rate = reader.rate, rate.isFinite, rate > 0, let day = reader.day,
      dayFormatter.date(from: day) != nil
    else { return nil }
    return ExchangeRate(usdPerEUR: rate, date: day)
  }
}
func currencyAmount(_ value: Double, _ currency: String) -> String {
  value.formatted(.currency(code: currency).locale(Locale(identifier: "en_US")))
}
// "$307.58 · ECB 1.1267 (2026-11-04)": the dollars behind a euro figure and the rate it was converted at.
func usdNote(_ usd: Double, rate: ExchangeRate) -> String {
  currencyAmount(usd, "USD") + " · ECB " + String(format: "%.4f", rate.usdPerEUR) + " (" + rate.date + ")"
}

func percent(_ v: Double) -> String { String(format: "%.0f %%", v * 100) }
// A category's share of all tokens. Input and output are often under 1 %, which a whole percent would round to 0,
// so shares that would print below 10 keep one decimal.
func share(_ n: Int, of total: Int) -> String {
  guard total > 0, n > 0 else { return total > 0 ? "0 %" : "" }
  let v = Double(n) / Double(total)
  if v < 0.001 { return "<0.1 %" }
  return v * 100 < 9.95 ? String(format: "%.1f %%", v * 100) : percent(v)
}
// The categories under the token and cost totals. Web search shows only when there was one.
func tokenDetails(_ b: Breakdown) -> [(String, String)] {
  func line(_ n: Int) -> String { exact(n) + (b.tokens > 0 ? " · " + share(n, of: b.tokens) : "") }
  return [
    ("Input", line(b.input)), ("Cache write", line(b.write)), ("Cache read", line(b.read)), ("Output", line(b.output)),
  ] + (b.searches > 0 ? [("Web search", exact(b.searches) + (b.searches == 1 ? " search" : " searches"))] : [])
}
func costDetails(_ b: Breakdown, _ money: (Double) -> String) -> [(String, String)] {
  [
    ("Input", money(b.cost.input)), ("Cache write", money(b.cost.write)), ("Cache read", money(b.cost.read)),
    ("Output", money(b.cost.output)),
  ] + (b.searches > 0 ? [("Web search", money(b.cost.search))] : [])
}

// Notifications. Each kind fires at most once for what it is about: a record once per day, each Claude week warning
// once per week, an update once per version. NoticeLog remembers what was sent, across launches.
struct NoticeLog: Codable, Equatable {
  var recordDay: String? = nil
  var week: [String] = []
  var update: String? = nil
}
struct Notice: Equatable {
  enum Kind: Equatable { case record(String), week(String), update(String) }
  var kind: Kind; var title: String; var body: String
}
func noted(_ n: Notice, in log: NoticeLog) -> NoticeLog {
  var log = log
  switch n.kind {
  case .record(let day): log.recordDay = day
  // Session warnings can come several times a day, so they get their own 6 places and never push a week's key out.
  case .week(let key):
    let all = log.week + [key], five = { (k: String) in k.hasPrefix("five|") }
    log.week = Array(all.filter { !five($0) }.suffix(12)) + Array(all.filter(five).suffix(6))
  case .update(let version): log.update = version
  }
  return log
}
// Today above every earlier day, once at least 5 earlier days had any cost.
func recordNotice(costByDay: [String: Double], today: String, log: NoticeLog, money: (Double) -> String) -> Notice? {
  guard log.recordDay != today, let now = costByDay[today], now > 0 else { return nil }
  let past = costByDay.filter { $0.key < today && $0.value > 0 }
  guard past.count >= 5, let best = past.max(by: { $0.value < $1.value }), now > best.value else { return nil }
  let when = dayFormatter.date(from: best.key).map { slovakDay.string(from: $0) } ?? best.key
  return Notice(
    kind: .record(today), title: "NOVÝ REKORD",
    body: "Dnes si prejebal už \(money(now)), viac než kedykoľvek predtým. Doterajší rekord bol \(money(best.value)), \(when).")
}
private let slovakDay: DateFormatter = {
  let f = DateFormatter(); f.dateFormat = "d. M."; f.locale = Locale(identifier: "sk_SK")
  f.timeZone = dayFormatter.timeZone; return f
}()
// The Claude plan's week: a warning when the pace runs out before the reset (from half the limit on), and another at
// 90 % used. `time` formats a moment, e.g. "so 07:00".
// `runsOut` is the forecast the banner shows (the faster of the week's and the last 24 hours' pace); without one it
// goes by the week's pace alone.
func weekNotice(
  used: Double, resetsAt: Date, now: Date, log: NoticeLog, runsOut: Date? = nil, time: (Date) -> String
) -> Notice? {
  guard resetsAt > now else { return nil }
  let week = String(Int((resetsAt.timeIntervalSince1970 / 3600).rounded()))
  if used >= 90, !log.week.contains(week + "|90") {
    return Notice(
      kind: .week(week + "|90"), title: "Claude týždeň: \(Int(used.rounded())) % minuté",
      body: "Zostáva \(max(0, Int((100 - used).rounded()))) %. Limit sa obnoví \(time(resetsAt)).")
  }
  if used >= 50, used < 90, !log.week.contains(week + "|pace"),
    let out = runsOut ?? weekRunsOut(used: used, resetsAt: resetsAt, now: now)
  {
    return Notice(
      kind: .week(week + "|pace"), title: "Claude týždeň dôjde skôr",
      body: "Pri tomto tempe minieš limit okolo \(time(out)), obnoví sa až \(time(resetsAt)). Minuté \(Int(used.rounded())) %.")
  }
  return nil
}
// The 5-hour limit about to run out: once per window, when the current pace empties it within 30 minutes.
func fiveHourNotice(_ f: LimitForecast?, now: Date, log: NoticeLog, time: (Date) -> String) -> Notice? {
  guard let f, f.used < 100, let out = f.runsOut, out.timeIntervalSince(now) <= 1_800 else { return nil }
  let key = "five|" + String(Int((f.resetsAt.timeIntervalSince1970 / 3600).rounded()))
  guard !log.week.contains(key) else { return nil }
  return Notice(
    kind: .week(key), title: "Session limit dôjde ~\(time(out))",
    body: "Minuté \(Int(f.used.rounded())) %. Pri tomto tempe ti zostáva asi \(untilText(out.timeIntervalSince(now))), reset o \(time(f.resetsAt)).")
}
func updateNotice(version: String, log: NoticeLog) -> Notice? {
  log.update == version
    ? nil
    : Notice(kind: .update(version), title: "EJAJ \(version) je vonku", body: "Otvor dashboard a klikni na Update.")
}

// Help: a short card per dashboard tab and one for the quick view. Each shows by itself the first time its place is
// opened, once, and after that only from the ? button. The keys already shown are kept in UserDefaults.
struct HelpTopic: Equatable { var title: String; var lines: [String] }
let helpTopics: [String: HelpTopic] = [
  "overview": HelpTopic(
    title: "Overview",
    lines: [
      "What you spent in the chosen range on the chosen platform. Platform (All, Claude, Codex) above applies to every tab but Limits, and Range to most of them.",
      "The cards total the tokens, the API cost and what the prompt cache saved. Most tokens are cheap cache reads, so the cost says more about the bill than the token count.",
      "The chart has one bar per day, or per hour with Today. Tokens / Cost above it picks what it measures. Hover it for a day's figures.",
      "Models lists every model with its tokens, cache hit rate and share of the cost. Click a column to sort.",
    ]),
  "calendar": HelpTopic(
    title: "Calendar",
    lines: [
      "One month with each day's tokens or API cost, as Tokens and Cost on the right say. Darker days used more and the month's biggest day has a flame. ‹ and › change the month.",
      "Claude week above the grid is your plan's weekly limit, the same numbers as /usage in Claude Code, and where the week is heading at this pace. Hover it for how many tokens a whole week holds. A click reads it again.",
      "Click a day for its hours and two banners: the day against the average same weekday, and its week against earlier weeks.",
    ]),
  "projects": HelpTopic(
    title: "Projects",
    lines: [
      "What each project cost in the chosen range, dearest first. A project is the git repository the session worked in.",
      "Click a project for its totals and sessions, then a session for its own breakdown.",
      "Rename gives a project your own name. Projects with the same name count as one.",
    ]),
  "sessions": HelpTopic(
    title: "Sessions",
    lines: [
      "Running now lists the sessions that sent a request in the last 10 minutes, with what they cost today.",
      "Below are the range's record sessions and then every session in one table. Search by title or project.",
      "Click any session for its cost, tokens and models.",
    ]),
  "records": HelpTopic(
    title: "Records",
    lines: [
      "The ten most expensive days, weeks or months of all time. Days, Weeks and Months on the right switch between them.",
      "The day, week or month you're in is green, with a TODAY, THIS WEEK or THIS MONTH badge.",
      "Click a record for the sessions that ran in it, each with only what it cost then, and a session for its breakdown.",
    ]),
  "patterns": HelpTopic(
    title: "Patterns",
    lines: [
      "When in the week the money goes: one square per hour of each weekday, darker where more was spent in the range.",
      "Weekday totals are on the right and hour totals below. Hover a square for its cost and the average for such a day.",
      "With Today chosen it shows today's hours instead, the current one ringed.",
    ]),
  "limits": HelpTopic(
    title: "Limits",
    lines: [
      "One row per weekly limit, from one reset to the next, newest first, for Claude or Codex as the picker above says. It counts all time, so it has no Range picker.",
      "Limit used is the highest share of the week EJAJ read in it. For Claude, EJAJ keeps each week's peak from the day it first read the limit, so older weeks say \"not read\". Codex writes its limit into its own logs, so its weeks have readings as far back as the logs go.",
      "API cost is what Claude Code or Codex spent that week at API prices, and Per whole limit what 100 % would have cost at that rate. Use on claude.ai, in the Claude desktop app or in Codex cloud tasks also fills the limit, so it errs low.",
    ]),
  "quick": HelpTopic(
    title: "Čo tu vidíš",
    lines: [
      "Koľko si dnes prejebal v cenách API, za Claude aj Codex spolu, a tokeny každého z nich.",
      "Hláška porovná dnešok s priemerným rovnakým dňom v týždni za posledných 12 týždňov a ukáže rozdiel v peniazoch aj v percentách.",
      "Keď je dnešok medzi 10 najdrahšími dňami, trofej ukáže jeho poradie. Celý rebríček je v Dashboarde v záložke Records.",
      "Dashboard (⌘O) otvorí okno so všetkým ostatným. Tam má každá záložka vlastný otáznik.",
    ]),
]
// Whether a place opens with its help, and the list of places to remember after it did.
func helpOnFirstVisit(_ key: String, seen: [String]) -> (show: Bool, seen: [String]) {
  guard helpTopics[key] != nil, !seen.contains(key) else { return (false, seen) }
  return (true, seen + [key])
}

// The year Wrapped is about: the current one, except in January (still the Christmas season), when it is the year that
// just ended.
func wrappedYear(_ now: Date) -> Int {
  let c = bratislava.dateComponents([.year, .month], from: now)
  return (c.year ?? 2026) - (c.month == 1 ? 1 : 0)
}
// EJAJ Wrapped: one year in numbers, from the daily rows, the hourly rows and the sessions of that year.
struct WrappedAmount: Equatable { var name: String; var cost: Double; var count = 0 }
struct Wrapped: Equatable {
  var year: Int
  var cost = 0.0; var tokens = 0; var requests = 0; var activeDays = 0
  var unpricedTokens = 0  // tokens of models without a price: in `tokens`, missing from `cost`
  var cache = CacheEffect()
  var firstDay: String? = nil
  var topDay: WrappedAmount? = nil  // name is the day
  var providers: [WrappedAmount] = []  // name is "claude" or "gpt"
  var models: [WrappedAmount] = []  // by cost, dearest first; count is requests
  var projects: [WrappedAmount] = []  // by cost; count is sessions
  var topSession: SessionTotal? = nil
  var busiestWeekday: Int? = nil  // 0 = Monday
  var busiestHour: Int? = nil
  var streak = 0; var streakEnd: String? = nil
  static func == (a: Wrapped, b: Wrapped) -> Bool {
    a.year == b.year && a.cost == b.cost && a.tokens == b.tokens && a.topDay == b.topDay && a.models == b.models
      && a.projects == b.projects && a.streak == b.streak && a.topSession?.id == b.topSession?.id
  }
}
// `countFrom` is the gear menu's Count from: days before it are left out of the sessions as they are of the rows.
func wrapped(year: Int, rows: [UsageRow], hourly: [UsageRow], sessions: [SessionUsage], countFrom: String? = nil) -> Wrapped {
  let prefix = String(year) + "-"
  let rows = rows.filter { $0.date.hasPrefix(prefix) }, hourly = hourly.filter { $0.date.hasPrefix(prefix) }
  var w = Wrapped(year: year)
  var byDay: [String: Double] = [:], byModel: [String: WrappedAmount] = [:], byProvider: [String: Double] = [:]
  for r in rows {
    let c = r.knownCost
    w.cost += c; w.tokens += r.tokens; w.requests += r.requests
    if r.cost == nil { w.unpricedTokens += r.tokens }
    byDay[r.date, default: 0] += c
    byProvider[r.provider, default: 0] += c
    var m = byModel[r.model] ?? WrappedAmount(name: r.model, cost: 0); m.cost += c; m.count += r.requests
    byModel[r.model] = m
  }
  w.cache = cacheEffect(rows)
  let days = Set(rows.filter { $0.tokens > 0 }.map(\.date)).sorted()
  w.activeDays = days.count; w.firstDay = days.first
  if let top = byDay.max(by: { $0.value < $1.value }), top.value > 0 { w.topDay = WrappedAmount(name: top.key, cost: top.value) }
  w.providers = byProvider.map { WrappedAmount(name: $0.key, cost: $0.value) }.sorted { $0.cost > $1.cost }
  w.models = byModel.values.filter { $0.cost > 0 }.sorted { $0.cost == $1.cost ? $0.name < $1.name : $0.cost > $1.cost }
  let totals = totalsBySession(
    sessions, from: max(prefix + "01-01", countFrom ?? ""), through: prefix + "12-31", provider: "all")
  w.projects = totalsByProject(totals).map { WrappedAmount(name: $0.name, cost: $0.cost, count: $0.sessions.count) }
  w.topSession = totals.max { $0.cost < $1.cost }
  let grid = weekHourGrid(hourly)
  let dayCost = grid.cells.map { $0.reduce(0) { $0 + $1.cost } }
  let hourCost = (0..<24).map { h in grid.cells.reduce(0) { $0 + $1[h].cost } }
  if let d = dayCost.indices.max(by: { dayCost[$0] < dayCost[$1] }), dayCost[d] > 0 { w.busiestWeekday = d }
  if let h = hourCost.indices.max(by: { hourCost[$0] < hourCost[$1] }), hourCost[h] > 0 { w.busiestHour = h }
  // The longest run of consecutive days with any use.
  var run = 0, previous: Date?
  for day in days {
    guard let d = dayFormatter.date(from: day) else { continue }
    let next = previous.flatMap { bratislava.date(byAdding: .day, value: 1, to: $0) }
    run = next.map { bratislava.isDate($0, inSameDayAs: d) } == true ? run + 1 : 1
    if run > w.streak { w.streak = run; w.streakEnd = day }
    previous = d
  }
  return w
}
