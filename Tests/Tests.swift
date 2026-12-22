import Foundation
@main struct Tests {
  static func main() throws {
    precondition(exact(1234567890) == "1,234,567,890")
    let fx = ExchangeRate.parse(
      Data("<Cube><Cube time='2026-09-15'><Cube currency='USD' rate='1.1539'/></Cube></Cube>".utf8))!
    precondition(abs(fx.convert(115.39, currency: "EUR") - 100) < 0.000001)
    precondition(fx.convert(115.39, currency: "USD") == 115.39)
    precondition(ExchangeRate.parse(Data("<Cube time='2026-09-15' currency='USD' rate='0'/>".utf8)) == nil)
    precondition(ExchangeRate.parse(Data("invalid".utf8)) == nil)
    precondition(currencyAmount(fx.convert(115.39, currency: "EUR"), "EUR") == "€100.00")
    do {
      // Weekly windows end Thu 3 Dec 2026 18:00 Bratislava (17:00 UTC). Rows at 17:00 Thu (last hour of this window)
      // and 18:00 Thu 26 Nov (first hour of it), 17:00 on 26 Nov (the week before), a Codex row that never counts,
      // and nothing in the week of 12–19 Nov (10 Nov is the week before it), which still gets an empty row.
      let reset = isoDate("2026-12-03T17:00:00Z")!
      func row(_ date: String, _ hour: Int, _ output: Int, provider: String = "claude") -> UsageRow {
        UsageRow(date: date, provider: provider, model: "claude-opus-4-8", source: "t", output: output, hour: hour)
      }
      let hourly = [
        row("2026-12-03", 17, 100), row("2026-11-26", 18, 50), row("2026-11-26", 17, 7), row("2026-11-10", 9, 3),
        row("2026-12-01", 9, 999, provider: "gpt"),
      ]
      let peaks = addWeekPeak(addWeekPeak([], used: 40, reset: reset.addingTimeInterval(-0.4)), used: 62, reset: reset)
      precondition(peaks == [WeekPeak(reset: reset.addingTimeInterval(-0.4), peak: 62)])
      let weeks = limitWeeks(hourly: hourly, reset: reset, peaks: peaks, now: reset.addingTimeInterval(-3_600))
      precondition(weeks.map(\.output) == [150, 7, 0, 3], "\(weeks.map(\.output))")
      precondition(weeks[0].end == reset && weeks[1].end == reset.addingTimeInterval(-604_800))
      precondition(weeks[0].peak == 62 && weeks[1].peak == nil && weeks[2].tokens == 0)
      precondition(abs(weeks[0].perLimit! - weeks[0].cost * 100 / 62) < 1e-9)
      // A reset already in the past moves on a week, so the newest row sits in the window that is running now.
      let later = limitWeeks(
        hourly: hourly, reset: reset.addingTimeInterval(-604_800), peaks: [], now: reset.addingTimeInterval(-60))
      precondition(later.map(\.output) == [150, 7, 0, 3] && later[0].end == reset)
      // Peaks from the 7 days of readings, one per window.
      let samples = [
        PlanSample(at: reset.addingTimeInterval(-700_000), week: 90, weekReset: reset.addingTimeInterval(-604_800)),
        PlanSample(at: reset.addingTimeInterval(-7_200), week: 30, weekReset: reset),
        PlanSample(at: reset.addingTimeInterval(-3_600), week: 35, weekReset: reset.addingTimeInterval(1)),
      ]
      precondition(weekPeaks(from: samples).map(\.peak) == [90, 35])
      precondition(LimitWeek(start: reset, end: reset, cost: 10, peak: 4).perLimit == nil)
      // A reset a fraction of a second late still starts the week on the hour.
      let late = limitWeeks(
        hourly: hourly, reset: reset.addingTimeInterval(0.4), peaks: [], now: reset.addingTimeInterval(-60))
      precondition(late.map(\.output) == [150, 7, 0, 3] && late[0].end == reset)
      // The reset moved from Tuesday 24 Nov to Thursday 3 Dec: the weeks before it keep their Tuesday boundaries and
      // their stored peaks, and the week between is 9 days long. Two peaks within the half hour count as the higher one.
      let tuesday = reset.addingTimeInterval(-9 * 86_400)
      let moved = [
        WeekPeak(reset: tuesday, peak: 80), WeekPeak(reset: tuesday.addingTimeInterval(-604_800), peak: 45),
        WeekPeak(reset: tuesday.addingTimeInterval(-604_800 + 900), peak: 55), WeekPeak(reset: reset, peak: 30),
      ]
      let shifted = limitWeeks(hourly: hourly, reset: reset, peaks: moved, now: reset.addingTimeInterval(-60))
      precondition(shifted[0].start == tuesday && shifted[1].end == tuesday)
      precondition(shifted[2].end == tuesday.addingTimeInterval(-604_800))
      precondition(shifted.prefix(3).map(\.peak) == [30, 80, 55], "\(shifted.map(\.peak))")
      precondition(shifted[0].output == 157 && shifted[1].output == 0, "\(shifted.map(\.output))")
      // An early reset on Thu 26 Nov cut short the week that would have ended Tue 1 Dec: the running week is a plain
      // 7 days, not snapped back to Tue 24 Nov.
      let early = [
        WeekPeak(reset: tuesday.addingTimeInterval(-604_800), peak: 10), WeekPeak(reset: tuesday, peak: 70),
        WeekPeak(reset: tuesday.addingTimeInterval(604_800), peak: 40), WeekPeak(reset: reset, peak: 20),
      ]
      let cut = limitWeeks(hourly: hourly, reset: reset, peaks: early, now: reset.addingTimeInterval(-60))
      precondition(cut[0].start == reset.addingTimeInterval(-604_800) && cut[0].peak == 20, "\(cut.map(\.start))")
      // A lower reading later in the week leaves the peak alone, and the list stays in reset order.
      let kept = addWeekPeak(addWeekPeak(peaks, used: 20, reset: reset), used: 50, reset: tuesday)
      precondition(kept.map(\.peak) == [50, 62] && kept.last?.reset == reset.addingTimeInterval(-0.4))
      precondition(weekPeaks(from: [PlanSample(at: reset, week: nil, weekReset: reset)]).isEmpty)
      precondition(LimitWeek(start: reset, end: reset, cost: 10, peak: 5).perLimit == 200)
      precondition(LimitWeek(start: reset, end: reset, cost: 0, peak: 50).perLimit == nil)
      // A model without a price marks its week.
      var odd = row("2026-12-02", 9, 10); odd.model = "mystery-model"
      precondition(limitWeeks(hourly: [odd], reset: reset, peaks: [], now: reset.addingTimeInterval(-60))[0].unpriced)
      odd.searches = 1000
      let searchedWeek = limitWeeks(hourly: [odd], reset: reset, peaks: [], now: reset.addingTimeInterval(-60))[0]
      precondition(searchedWeek.cost == 10 && searchedWeek.unpriced)
      // The cards leave out the running week and empty weeks; an even count takes the middle two for the median.
      func w(_ cost: Double, _ peak: Double?, tokens: Int = 1) -> LimitWeek {
        LimitWeek(start: reset, end: reset, tokens: tokens, cost: cost, peak: peak)
      }
      let sum = limitSummary([w(999, 90), w(10, 50), w(30, 100), w(0, nil, tokens: 0), w(20, 40), w(40, 20)])
      precondition(sum.weeks == 4 && sum.averageCost == 25 && sum.dearest == 40, "\(sum)")
      precondition(sum.peaks == 4 && sum.full == 1 && sum.averagePeak == 52.5)
      precondition(sum.medianLimit == 40 && sum.cheapestLimit == 20 && sum.dearestLimit == 200, "\(sum)")
      precondition(limitSummary([w(5, 50)]) == LimitSummary())
      // No usage at all still gives the week that is running.
      let none = limitWeeks(hourly: [], reset: reset, peaks: [], now: reset.addingTimeInterval(-60))
      precondition(none.count == 1 && none[0].start == reset.addingTimeInterval(-604_800))
      // Codex windows come from the resets its logs hold. R1 and R2 are a week apart; R3 resets three days after
      // R2, so the R2 window ended early when R3's began. R0 sits ten days before R1, leaving a 3-day stretch without
      // a reading, which gets a short plain week. A week of usage before R0 gets a plain week too, and the Claude row
      // never counts. `now` is past R3, so a plain week runs on after it.
      let r1 = isoDate("2026-11-05T10:00:00Z")!, day: TimeInterval = 86_400
      let r0 = r1.addingTimeInterval(-10 * day), r2 = r1.addingTimeInterval(7 * day)
      let r3 = r2.addingTimeInterval(3 * day)
      let codexPeaks = [
        WeekPeak(reset: r0, peak: 30), WeekPeak(reset: r1, peak: 40),
        WeekPeak(reset: r2.addingTimeInterval(1), peak: 100), WeekPeak(reset: r3, peak: 12),
      ]
      func gpt(_ at: Date, _ output: Int) -> UsageRow {
        let local = dayFormatter.string(from: at), hour = bratislava.component(.hour, from: at)
        return UsageRow(date: local, provider: "gpt", model: "gpt-5.5", source: "t", output: output, hour: hour)
      }
      let codexHourly = [
        gpt(r3.addingTimeInterval(day), 1), gpt(r3.addingTimeInterval(-day), 2),
        gpt(r2.addingTimeInterval(-5 * day), 4), gpt(r1.addingTimeInterval(-day), 8),
        gpt(r1.addingTimeInterval(-8 * day), 16),
        gpt(r0.addingTimeInterval(-day), 32), gpt(r0.addingTimeInterval(-9 * day), 64),
        // Spark has a limit of its own, so its usage stays out of the plan's weeks.
        UsageRow(
          date: dayFormatter.string(from: r1), provider: "gpt", model: "gpt-5.3-codex-spark", source: "t", output: 500,
          hour: 9),
        UsageRow(
          date: dayFormatter.string(from: r1), provider: "claude", model: "claude-opus-5", source: "t", output: 999,
          hour: 9),
      ]
      let cw = codexLimitWeeks(hourly: codexHourly, peaks: codexPeaks, now: r3.addingTimeInterval(day))
      let w7 = 7 * day
      precondition(cw.map(\.end) == [r3 + w7, r3, r3 - w7, r1, r1 - w7, r0, r0 - w7], "\(cw.map(\.end))")
      precondition(cw.map(\.start) == [r3, r3 - w7, r1, r1 - w7, r0, r0 - w7, r0 - 2 * w7], "\(cw.map(\.start))")
      precondition(cw.map(\.peak) == [nil, 12, 100, 40, nil, 30, nil], "\(cw.map(\.peak))")
      precondition(cw.map(\.output) == [1, 2, 4, 8, 16, 32, 64], "\(cw.map(\.output))")
      precondition(codexLimitWeeks(hourly: codexHourly, peaks: [], now: r3).isEmpty)
      // A gap of half an hour joins the window above it; a gap of 7 days and 2 hours is one longer plain week.
      let tight = codexLimitWeeks(
        hourly: [], peaks: [WeekPeak(reset: r1, peak: 5), WeekPeak(reset: r1 + w7 + 1_800, peak: 6)], now: r1)
      precondition(tight.map(\.start) == [r1, r1 - w7] && tight.map(\.end) == [r1 + w7 + 1_800, r1], "\(tight)")
      let loose = codexLimitWeeks(
        hourly: [], peaks: [WeekPeak(reset: r1, peak: 5), WeekPeak(reset: r1 + 2 * w7 + 7_200, peak: 6)], now: r1)
      precondition(loose.map(\.start) == [r1 + w7 + 7_200, r1, r1 - w7], "\(loose)")
      // The first use falls in the hour the oldest window starts in, a few minutes before it: that row takes it in.
      let firstHour = codexLimitWeeks(
        hourly: [gpt(r1 - w7, 3)], peaks: [WeekPeak(reset: r1.addingTimeInterval(300), peak: 5)], now: r1)
      precondition(firstHour.count == 1 && firstHour[0].start == r1 - w7 && firstHour[0].output == 3, "\(firstHour)")
      // The weekly entry of Codex's rate_limits, wherever it sits; a plan with only a 30-day window has none.
      let at = "2026-12-17T12:00:00Z", parse = { (s: String) in isoDate(s) }
      let both: [String: Any] = [
        "primary": ["used_percent": 82.0, "window_minutes": 300, "resets_at": 1_797_522_360],
        "secondary": ["used_percent": 13.0, "window_minutes": 10_080, "resets_at": 1_798_109_160],
      ]
      let read = Collector.codexWeekly(both, at: at, date: parse)!
      precondition(read.used == 13 && read.reset == Date(timeIntervalSince1970: 1_798_109_160))
      func weekly(_ w: [String: Any]) -> [String: Any] {
        ["primary": w.merging(["window_minutes": 10_080]) { a, _ in a }]
      }
      let monthly: [String: Any] = [
        "primary": ["used_percent": 4, "window_minutes": 43_200, "resets_at": 1_798_109_160]
      ]
      precondition(Collector.codexWeekly(monthly, at: at, date: parse) == nil)
      precondition(Collector.codexWeekly(nil, at: at, date: parse) == nil)
      let fromWait = Collector.codexWeekly(weekly(["used_percent": 7, "resets_in_seconds": 60]), at: at, date: parse)!
      precondition(fromWait.used == 7 && fromWait.reset == isoDate(at)!.addingTimeInterval(60))
      // resets_at wins over resets_in_seconds.
      let atBoth = weekly(["used_percent": 7, "resets_at": 1_798_109_160, "resets_in_seconds": 60])
      let preferred = Collector.codexWeekly(atBoth, at: at, date: parse)!
      precondition(preferred.reset == Date(timeIntervalSince1970: 1_798_109_160))
      // 0 % names a window that never started; a reset in milliseconds, in the past or without a readable record
      // time is no reading; nor is a window without its percentage.
      for bad in [
        weekly(["used_percent": 0, "resets_at": 1_798_109_160]),
        weekly(["used_percent": 5, "resets_at": 1_798_109_160_000]),
        weekly(["used_percent": 5, "resets_at": 1_700_000_000]), weekly(["resets_at": 1_798_109_160]),
      ] {
        precondition(Collector.codexWeekly(bad, at: at, date: parse) == nil, "\(bad)")
      }
      precondition(Collector.codexWeekly(atBoth, at: "garbage", date: parse) == nil)
      print("PASS: weekly limit windows, their peaks and the cost of a whole limit")
    }
    print("PASS: exact token formatting, ECB rate parsing, conversion direction, invalid rates")
    for (id, name) in [
      ("claude-opus-5-5", "Opus 5.5"), ("claude-opus-5-6", "Opus 5.6"), ("claude-sonnet-5-6", "Sonnet 5.6"),
      ("claude-fable-5-1", "Fable 5.1"), ("claude-fable-5-2", "Fable 5.2"), ("claude-opus-5", "Opus 5"),
      ("claude-opus-4-8", "Opus 4.8"), ("claude-haiku-5-5", "Haiku 5.5"), ("gpt-5.6-sol", "GPT-5.6 Sol"),
      ("gpt-6-astra", "GPT-6 Astra"), ("gpt-5.3-codex-spark", "GPT-5.3 Codex Spark"), ("gpt-5.5", "GPT-5.5"),
      ("gpt-5-codex", "GPT-5 Codex"), ("codex-auto-review", "Codex Auto Review"), ("unknown", "Unknown model"),
      ("claude-opus-4-5-20251101", "Opus 4.5 20251101"),
    ] { precondition(modelName(id) == name, "\(id) → \(modelName(id))") }
    print("PASS: model display names")
    // 2026-11-03 is a Tuesday. Earlier Tuesdays 10 and 20, a Monday 100, a zero day and a Tuesday too old to count.
    let costs = [
      "2026-10-27": 10.0, "2026-10-20": 20.0, "2026-10-26": 100.0, "2026-10-13": 0, "2026-08-04": 500,
      "2026-11-03": 12, "2026-11-10": 999,
    ]
    let tue = dayAverage(costs, on: "2026-11-03")!
    precondition(tue.weekday == "Tuesday" && tue.average == 15 && tue.days == 2 && tue.difference == -3)
    precondition(tue.percent == -20 && tue.level == "Below average" && tue.basis == "average Tuesday")
    // No earlier Sunday: falls back to the 30 days before it (10, 20, 100, 12).
    let sun = dayAverage(costs, on: "2026-11-08")!
    precondition(sun.weekday == nil && sun.days == 4 && sun.average == 35.5 && sun.cost == 0)
    precondition(sun.level == "Way below average" && sun.basis == "30-day average")
    precondition(dayAverage(["2026-11-03": 5], on: "2026-11-03") == nil && dayAverage(costs, on: "bad") == nil)
    precondition(dayAverage(costs, on: "2026-11-10")!.level == "Way above average")
    print("PASS: calendar day against the weekday and 30-day average")
    // Week of Mon 2026-11-02. Earlier weeks: 26 Oct (100 + 10), 19 Oct (20), 12 Oct (0, skipped); 3 Aug is too old.
    let running = weekAverage(costs, on: "2026-11-03", today: "2026-11-04")!
    precondition(running.monday == "2026-11-02" && running.days == 3 && running.span == "Mon–Wed")
    precondition(running.cost == 12 && running.average == 65 && running.fullAverage == 65 && running.weeks == 2)
    precondition(running.level == "Way below average")
    let monOnly = weekAverage(costs, on: "2026-11-02", today: "2026-11-02")!
    precondition(monOnly.days == 1 && monOnly.span == "Mon" && monOnly.average == 50 && monOnly.fullAverage == 65)
    let finished = weekAverage(costs, on: "2026-11-08", today: "2026-11-20")!
    precondition(finished.days == 7 && finished.span == "week" && finished.cost == 12 && finished.monday == "2026-11-02")
    let next = weekAverage(costs, on: "2026-11-12", today: "2026-11-20")!
    precondition(next.monday == "2026-11-09" && next.cost == 999 && next.weeks == 3 && next.level == "Way above average")
    precondition(weekAverage(costs, on: "2026-11-20", today: "2026-11-04") == nil)
    precondition(weekAverage(["2026-11-03": 5], on: "2026-11-03", today: "2026-11-04") == nil)
    print("PASS: calendar week against the average week, running weeks against the same days")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);
    defer { try? FileManager.default.removeItem(at: root) }
    let c = root.appendingPathComponent(".codex/sessions"), a = root.appendingPathComponent(".claude/projects")
    try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true);
    try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
    func event(_ i: Int, _ o: Int, week: Double? = nil) -> [String: Any] {
      [
        "timestamp": "2026-09-05T12:00:00Z", "type": "event_msg",
        "payload": [
          "type": "token_count",
          "rate_limits": week.map {
            ["secondary": ["used_percent": $0, "window_minutes": 10_080, "resets_at": 1_789_000_000]]
          } as Any,
          "info": [
            "total_token_usage": ["input_tokens": i, "cached_input_tokens": 20, "output_tokens": o],
            "last_token_usage": ["input_tokens": i, "cached_input_tokens": 20, "output_tokens": o],
          ],
        ],
      ]
    }
    // The first token_count arrives before turn_context names the model; it must still count for gpt-5.6-sol.
    let events: [[String: Any]] = [
      event(100, 10, week: 9), ["type": "turn_context", "payload": ["model": "gpt-5.6-sol"]], event(100, 10),
      event(150, 15, week: 12),
      // Spark's own limit rides along in the same session; it isn't the plan's.
      [
        "timestamp": "2026-09-05T12:00:00Z", "type": "event_msg",
        "payload": [
          "type": "token_count",
          "rate_limits": [
            "limit_id": "codex_bengalfox",
            "primary": ["used_percent": 50, "window_minutes": 10_080, "resets_at": 1_788_900_000],
          ],
        ],
      ],
    ]
    let lines = try events.map { String(data: try JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
      .joined(separator: "\n");
    try lines.write(to: c.appendingPathComponent("one.jsonl"), atomically: true, encoding: .utf8)
    // A Spark session logs Spark's limit under the plan's id; it isn't the plan's either.
    // Its reading comes before the turn_context that names the model, and still waits for it.
    let spark: [[String: Any]] = [
      [
        "timestamp": "2026-09-05T12:00:00Z", "type": "event_msg",
        "payload": [
          "type": "token_count",
          "rate_limits": [
            "limit_id": "codex",
            "primary": ["used_percent": 70, "window_minutes": 10_080, "resets_at": 1_788_800_000],
          ],
        ],
      ],
      ["type": "turn_context", "payload": ["model": "gpt-5.3-codex-spark"]],
    ]
    let sparkRoot = root.appendingPathComponent("spark")
    let sparkLogs = sparkRoot.appendingPathComponent(".codex/sessions")
    try FileManager.default.createDirectory(at: sparkLogs, withIntermediateDirectories: true)
    try spark.map { String(data: try JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
      .joined(separator: "\n")
      .write(to: sparkLogs.appendingPathComponent("one.jsonl"), atomically: true, encoding: .utf8)
    precondition(Collector(environment: [:]).collect(home: sparkRoot).codexWeekPeaks == [])
    let msg: [String: Any] = [
      "timestamp": "2026-09-05T12:00:00Z", "requestId": "req",
      "message": [
        "id": "m", "model": "claude-opus-5",
        "usage": [
          "input_tokens": 5, "cache_read_input_tokens": 100, "cache_creation_input_tokens": 40,
          "cache_creation": ["ephemeral_1h_input_tokens": 30], "output_tokens": 10,
        ],
      ],
    ]
    let line = String(data: try JSONSerialization.data(withJSONObject: msg), encoding: .utf8)!;
    try (line + "\n" + line).write(to: a.appendingPathComponent("one.jsonl"), atomically: true, encoding: .utf8)
    let collector = Collector(environment: [:]); let data = collector.collect(home: root);
    let g = data.rows.first { $0.provider == "gpt" }!; let cl = data.rows.first { $0.provider == "claude" }!
    precondition(g.input == 130 && g.cached == 20 && g.output == 15 && g.requests == 2)
    precondition(g.model == "gpt-5.6-sol" && !data.rows.contains { $0.model == "unknown" })
    // The Codex weekly limit in the logs: one week, its highest reading.
    precondition(data.codexWeekPeaks == [WeekPeak(reset: Date(timeIntervalSince1970: 1_789_000_000), peak: 12)])
    // Hourly rows: 12:00Z is 14:00 in Bratislava; per-hour totals add up to the daily rows and stay out of rows.
    let hours = data.hourly ?? []
    precondition(hours.count == 2 && hours.allSatisfy { $0.hour == 14 && $0.date == "2026-09-05" })
    precondition(hours.reduce(0) { $0 + $1.tokens } == data.rows.reduce(0) { $0 + $1.tokens })
    precondition(data.rows.allSatisfy { $0.hour == nil })
    let legacy = try JSONDecoder().decode(
      Dataset.self,
      from: Data(
        "{\"version\":1,\"updatedAt\":\"x\",\"timezone\":\"Europe/Bratislava\",\"rows\":[],\"skipped\":0,\"unreadable\":0}"
          .utf8))
    precondition(legacy.hourly == nil)
    print("PASS: hourly rows, legacy snapshots without them")
    let savedRow = UsageRow(date: "2026-09-05", provider: "gpt", model: "gpt-6-sol", source: "saved")
    let completeSnapshot = Dataset(updatedAt: "old", rows: [savedRow])
    let partialSnapshot = Dataset(
      updatedAt: "partial", rows: [UsageRow(date: "2026-09-06", provider: "gpt", model: "gpt-6-sol", source: "new")],
      unreadable: 1)
    let fullSnapshot = Dataset(updatedAt: "full", rows: partialSnapshot.rows)
    let partialDecision = refreshDecision(current: completeSnapshot, incoming: partialSnapshot)
    precondition(partialDecision == RefreshDecision(adopt: false, persist: false))
    precondition(
      refreshDecision(current: nil, incoming: partialSnapshot) == RefreshDecision(adopt: true, persist: false))
    precondition(
      refreshDecision(current: completeSnapshot, incoming: fullSnapshot) == RefreshDecision(adopt: true, persist: true))
    print("PASS: incomplete refreshes preserve complete history and never save partial snapshots")
    precondition(cl.write == 10 && cl.write1h == 30 && cl.requests == 1)
    let p = UsageRow(
      date: "", provider: "claude", model: "claude-opus-5", source: "test", input: 1_000_000, cached: 1_000_000,
      write: 1_000_000, write1h: 1_000_000, output: 1_000_000)
    precondition(p.cost == 46.75 && p.tokens == 5_000_000)
    // Dated prices: before the first entry the bundled price applies, afterwards the latest entry not after the row.
    let priceFile = root.appendingPathComponent("pricing.json")
    try """
    {"claude-opus-5": [{"from": "2026-10-01", "rates": [1, 1, 1, 1, 1]}, {"from": "2026-11-01", "rates": [2, 2, 2, 2, 2]}],
     "gpt-7": [10, 1, 12.5, 50, 20], "broken": "x"}
    """.write(to: priceFile, atomically: true, encoding: .utf8)
    Pricing.load(priceFile)
    precondition(Pricing.fileError?.contains("broken") == true)
    func priced(_ date: String, _ model: String = "claude-opus-5") -> Double? {
      UsageRow(date: date, provider: "claude", model: model, source: "test", input: 1_000_000).cost
    }
    precondition(priced("2026-09-30") == 5 && priced("2026-10-01") == 1 && priced("2026-10-31") == 1)
    precondition(
      priced("2026-11-01") == 2 && priced("2026-12-01", "gpt-7") == 10 && priced("2026-12-01", "gpt-8") == nil)
    Pricing.load(root.appendingPathComponent("missing.json"))
    precondition(Pricing.fileError == nil && priced("2026-12-01") == 5 && priced("2026-12-01", "gpt-7") == nil)
    let unreadablePricing = root.appendingPathComponent("unreadable-pricing")
    try FileManager.default.createDirectory(at: unreadablePricing, withIntermediateDirectories: false)
    Pricing.load(unreadablePricing)
    precondition(Pricing.fileError != nil && priced("2026-12-01") == 5)
    try FileManager.default.removeItem(at: unreadablePricing)
    Pricing.load(root.appendingPathComponent("missing.json"))
    print("PASS: pricing.json overrides, dated prices, missing-file fallback, unreadable-file error")
    let out = String(data: try JSONEncoder().encode(data), encoding: .utf8)!;
    precondition(!out.contains("requestId") && !out.contains(root.path))
    func rowsJSON(_ d: Dataset) throws -> Data {
      let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return try e.encode(d.rows)
    }
    let baseline = try rowsJSON(data)
    let cached = collector.collect(home: root)
    precondition(collector.scans == 1 && collector.filesRead == 2 && (try! rowsJSON(cached)) == baseline)
    // Irrelevant records larger than a read chunk must not affect token totals.
    let large = String(
      data: try JSONSerialization.data(withJSONObject: [
        "type": "irrelevant", "content": String(repeating: "x", count: 200_000),
      ]), encoding: .utf8)!
    try (large + "\n" + lines).write(to: c.appendingPathComponent("one.jsonl"), atomically: true, encoding: .utf8)
    let changed = collector.collect(home: root)
    precondition(collector.scans == 2 && collector.filesRead == 3 && (try! rowsJSON(changed)) == baseline)
    let appended = String(data: try JSONSerialization.data(withJSONObject: event(180, 20)), encoding: .utf8)!
    let handle = try FileHandle(forWritingTo: c.appendingPathComponent("one.jsonl")); try handle.seekToEnd();
    try handle.write(contentsOf: Data(("\n" + appended).utf8)); try handle.close()
    let updated = collector.collect(home: root).rows.first { $0.provider == "gpt" }!
    precondition(collector.scans == 3 && updated.input == 160 && updated.output == 20 && updated.requests == 3)
    // Truncation and removal must invalidate the cache, without accumulating old totals.
    try lines.write(to: c.appendingPathComponent("one.jsonl"), atomically: true, encoding: .utf8)
    precondition((try! rowsJSON(collector.collect(home: root))) == baseline && collector.scans == 4)
    try FileManager.default.removeItem(at: a.appendingPathComponent("one.jsonl"))
    precondition(collector.collect(home: root).rows.allSatisfy { $0.provider == "gpt" } && collector.scans == 5)
    try line.write(to: a.appendingPathComponent("new.jsonl"), atomically: true, encoding: .utf8)
    precondition((try! rowsJSON(collector.collect(home: root))) == baseline && collector.scans == 6)
    // Duplicate sessions across cached files must still be counted only once.
    try lines.write(to: c.appendingPathComponent("two.jsonl"), atomically: true, encoding: .utf8)
    // Both files must identify the same session for cross-file deduplication.
    let meta = "{\"type\":\"session_meta\",\"payload\":{\"id\":\"shared-session\"}}\n"
    try (meta + lines).write(to: c.appendingPathComponent("one.jsonl"), atomically: true, encoding: .utf8)
    try (meta + lines).write(to: c.appendingPathComponent("two.jsonl"), atomically: true, encoding: .utf8)
    precondition((try! rowsJSON(collector.collect(home: root))) == baseline)
    let reads = collector.filesRead
    try line.write(to: a.appendingPathComponent("duplicate.jsonl"), atomically: true, encoding: .utf8)
    precondition((try! rowsJSON(collector.collect(home: root))) == baseline && collector.filesRead == reads + 1)
    precondition(collector.groups.isEmpty && collector.seen.isEmpty)
    // Codex compresses finished rollouts to .jsonl.zst; totals must not change.
    func zst(_ text: String) -> Data {
      let src = Data(text.utf8); var dst = Data(count: ZSTD_compressBound(src.count))
      let n = dst.withUnsafeMutableBytes { d in
        src.withUnsafeBytes { s in ZSTD_compress(d.baseAddress, d.count, s.baseAddress, s.count, 3) }
      }
      precondition(ZSTD_isError(n) == 0); return dst.prefix(n)
    }
    let z = root.appendingPathComponent("zst"), zc = z.appendingPathComponent(".codex/sessions");
    try FileManager.default.createDirectory(at: zc, withIntermediateDirectories: true)
    let plain = zc.appendingPathComponent("rollout.jsonl"), packed = zc.appendingPathComponent("rollout.jsonl.zst")
    try lines.write(to: plain, atomically: true, encoding: .utf8)
    let zcollector = Collector(environment: [:]), plainRows = try rowsJSON(zcollector.collect(home: z))
    // Mid-compression both copies exist, here without session_meta, so only the file name identifies the session.
    try zst(lines).write(to: packed)
    precondition(
      (try! rowsJSON(zcollector.collect(home: z))) == plainRows && zcollector.filesRead == 2 && zcollector.scans == 2)
    try FileManager.default.removeItem(at: plain)
    precondition(
      (try! rowsJSON(zcollector.collect(home: z))) == plainRows && zcollector.filesRead == 2 && zcollector.scans == 3)
    precondition((try! rowsJSON(zcollector.collect(home: z))) == plainRows && zcollector.scans == 3)
    // Incompressible records span several input and output chunks; concatenated frames decode in order.
    let noise = String(
      data: try JSONSerialization.data(withJSONObject: [
        "type": "irrelevant", "content": (0..<20_000).map { _ in UUID().uuidString }.joined(),
      ]), encoding: .utf8)!
    let grown = zst(meta + noise + "\n" + lines) + zst("\n" + appended)
    precondition(grown.count > 2 * ZSTD_DStreamInSize())
    try grown.write(to: packed)
    let zrow = zcollector.collect(home: z).rows.first { $0.provider == "gpt" }!
    precondition(
      zcollector.filesRead == 3 && zcollector.scans == 4 && zrow.input == 160 && zrow.output == 20 && zrow.requests == 3
    )
    // A truncated archive is reported and reread on the next refresh, never cached.
    try grown.prefix(grown.count / 2).write(to: packed)
    precondition(zcollector.collect(home: z).unreadable == 1 && zcollector.filesRead == 4)
    precondition(zcollector.collect(home: z).unreadable == 1 && zcollector.filesRead == 5)
    try grown.write(to: packed)
    let restored = zcollector.collect(home: z)
    precondition(
      restored.unreadable == 0 && restored.rows.first { $0.provider == "gpt" }!.requests == 3
        && zcollector.filesRead == 6)
    print(
      "PASS: .jsonl.zst rollouts, .jsonl/.zst deduplication, multi-chunk and multi-frame decoding, truncated archives")
    print("PASS: refresh caching, append, truncation, creation, deletion, large records, released scratch state")
    print("PASS: native collector deduplication, cumulative deltas, cache split, pricing, metadata-only export")

    // Price modifiers: each row's tier multiplies the model's list rates.
    Pricing.load(root.appendingPathComponent("missing.json"))
    func row(_ model: String, _ tier: String?, provider: String = "claude", searches: Int? = nil) -> UsageRow {
      UsageRow(
        date: "2026-11-05", provider: provider, model: model, source: "test", input: 1_000_000, cached: 1_000_000,
        write: 1_000_000, write1h: 1_000_000, output: 1_000_000, tier: tier, searches: searches)
    }
    func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-9 } ?? false }
    // Opus 5.5: $4 input, $0.20 cache read, $5 and $8 writes, $20 output; fast mode doubles all of it.
    precondition(near(row("claude-opus-5-5", nil).cost, 37.2) && near(row("claude-opus-5-5", "fast").cost, 74.4))
    precondition(near(row("claude-opus-5-5", "fast+us").cost, 74.4 * 1.1))
    precondition(near(row("claude-opus-5-5", "us").cost, 37.2 * 1.1))
    // Haiku 5.5 over 100K: $0.50 input, $0.05 cache read, $0.625 and $1 writes, $2.50 output.
    precondition(near(row("claude-haiku-5-5", nil).cost, 0.935) && near(row("claude-haiku-5-5", "long").cost, 4.675))
    // Sonnet 5.5 cache reads are 0.05x input. A model without a fast price keeps its list price.
    precondition(near(row("claude-sonnet-5-5", nil).costParts?.read, 0.1))
    precondition(row("claude-fable-5-1", "fast").cost == row("claude-fable-5-1", nil).cost)
    // Fable 5.2: $8 input, $0.20 cache read, $10 and $16 writes, $40 output; fast mode doubles all of it.
    precondition(near(row("claude-fable-5-2", nil).cost, 74.2) && near(row("claude-fable-5-2", "fast").cost, 148.4))
    precondition(near(row("claude-fable-5-2", "fast+us").cost, 148.4 * 1.1))
    let fable = row("claude-fable-5-2", nil).costParts
    precondition(near(fable?.input, 8) && near(fable?.read, 0.2) && near(fable?.write, 26) && near(fable?.output, 40))
    var fable5m = row("claude-fable-5-2", nil)
    fable5m.write1h = 0
    precondition(near(fable5m.costParts?.write, 10))
    // Opus 5.6 and Sonnet 5.6 cost what the 5.5 models do. Fast mode doubles Opus 5.6; Sonnet 5.6 has none.
    precondition(Pricing.rates("claude-opus-5-6", on: "2026-12-22") == [4, 0.2, 5, 20, 8])
    precondition(Pricing.rates("claude-sonnet-5-6", on: "2026-12-22") == [2, 0.1, 2.5, 10, 4])
    precondition(near(row("claude-opus-5-6", nil).cost, 37.2) && near(row("claude-opus-5-6", "fast").cost, 74.4))
    precondition(near(row("claude-opus-5-6", "fast+us").cost, 74.4 * 1.1))
    precondition(near(row("claude-sonnet-5-6", nil).cost, 18.6))
    precondition(near(row("claude-sonnet-5-6", "us").cost, 18.6 * 1.1))
    precondition(near(row("claude-sonnet-5-6", "fast").cost, 18.6))
    // OpenAI long context: 2x input-side, 1.5x output. gpt-5.5 fast is 2.5x.
    let longRow = row("gpt-6.1-sol", "long", provider: "gpt")
    precondition(near(longRow.costParts?.input, 4) && near(longRow.costParts?.output, 15))
    precondition(near(longRow.costParts?.read, 0.2) && near(row("gpt-5.5", "fast", provider: "gpt").costParts?.output, 75))
    let sol = row("gpt-6.2-sol", nil, provider: "gpt")
    for model in ["gpt-6.2-astra", "gpt-6.3-astra"] {
      let parts = row(model, nil, provider: "gpt").costParts
      precondition(Pricing.rates(model, on: "2026-12-17") == [8, 0.4, 10, 40, 20])
      precondition(near(parts?.input, 8) && near(parts?.read, 0.4) && near(parts?.write, 30) && near(parts?.output, 40))
      precondition(near(row(model, "fast", provider: "gpt").cost, 156.8))
      precondition(near(row(model, "long", provider: "gpt").cost, 136.8))
      precondition(near(row(model, "fast+long", provider: "gpt").cost, 273.6))
      precondition(!Pricing.isLong(model, prompt: 272_000) && Pricing.isLong(model, prompt: 272_001))
    }
    precondition(near(sol.cost, 19.6) && near(row("gpt-6.2-sol", "fast", provider: "gpt").cost, 39.2))
    // Web searches: $10 per 1,000, on top of the tokens.
    let searched = row("claude-opus-5-5", nil, searches: 1000)
    precondition(near(searched.cost, 47.2) && near(searched.costParts?.search, 10) && searched.tokens == 5_000_000)
    let unknownSearch = row("mystery-model", nil, provider: "gpt", searches: 1000)
    precondition(unknownSearch.cost == nil && near(unknownSearch.knownCost, 10))
    precondition(topPeriods([unknownSearch]).first?.cost == 10 && topPeriods([unknownSearch]).first?.unpriced == true)
    var hourlyUnknownSearch = unknownSearch; hourlyUnknownSearch.hour = 9
    let searchGrid = weekHourGrid([hourlyUnknownSearch])
    precondition(searchGrid.cells.flatMap { $0 }.reduce(0) { $0 + $1.cost } == 10)
    let split = breakdown([searched, row("claude-unpriced", "fast"), unknownSearch])
    precondition(split.input == 3_000_000 && split.write == 6_000_000 && split.read == 3_000_000)
    precondition(split.output == 3_000_000 && split.searches == 2000 && near(split.cost.total, 57.2))
    precondition(near(split.cost.write, 13) && near(split.cost.search, 20) && split.tokens == 15_000_000)
    precondition(
      usdNote(307.58, rate: ExchangeRate(usdPerEUR: 1.1267, date: "2026-11-04")) == "$307.58 · ECB 1.1267 (2026-11-04)")
    print("PASS: fast, US-only, long-context and web search prices, cost breakdown, USD note")

    // The collector sorts every request into its tier.
    let t = root.appendingPathComponent("tiers"), tc = t.appendingPathComponent(".codex/sessions")
    let tp = t.appendingPathComponent(".claude/projects/p")
    try FileManager.default.createDirectory(at: tc, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tp, withIntermediateDirectories: true)
    func json(_ o: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)! }
    func claude(_ id: String, _ model: String, _ usage: [String: Any]) -> String {
      json(["timestamp": "2026-11-05T09:00:00Z", "requestId": "r-" + id, "message": ["id": id, "model": model, "usage": usage]])
    }
    let claudeLines = [
      // A streamed response: the first copy reports the searches, the fuller second copy wins on tokens.
      claude(
        "fast", "claude-opus-5-5",
        ["input_tokens": 1, "output_tokens": 1, "speed": "fast", "server_tool_use": ["web_search_requests": 2]]),
      claude("fast", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 10, "speed": "fast"]),
      claude("us", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1, "inference_geo": "us"]),
      claude("big", "claude-haiku-5-5", ["input_tokens": 5, "cache_read_input_tokens": 150_000, "output_tokens": 1]),
      claude("small", "claude-haiku-5-5", ["input_tokens": 5, "cache_read_input_tokens": 50_000, "output_tokens": 1]),
      claude("plain", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1, "speed": "standard", "inference_geo": "global"]),
    ]
    try claudeLines.joined(separator: "\n").write(to: tp.appendingPathComponent("s.jsonl"), atomically: true, encoding: .utf8)
    func tokenCount(_ ts: String, _ input: Int, _ cached: Int, _ output: Int, total: (Int, Int, Int)) -> String {
      json([
        "timestamp": ts, "type": "event_msg",
        "payload": [
          "type": "token_count",
          "info": [
            "total_token_usage": ["input_tokens": total.0, "cached_input_tokens": total.1, "output_tokens": total.2],
            "last_token_usage": ["input_tokens": input, "cached_input_tokens": cached, "output_tokens": output],
          ],
        ],
      ])
    }
    let codexLines = [
      json(["type": "session_meta", "payload": ["id": "tiered"]]),
      json(["type": "turn_context", "payload": ["model": "gpt-6.1-sol", "service_tier": "priority"]]),
      tokenCount("2026-11-05T09:00:00Z", 300_000, 280_000, 10, total: (300_000, 280_000, 10)),
      json(["type": "event_msg", "payload": ["type": "thread_settings_applied", "thread_settings": ["service_tier": "default"]]]),
      tokenCount("2026-11-05T09:01:00Z", 1000, 0, 5, total: (301_000, 280_000, 15)),
      // A turn without a tier keeps the last one.
      json(["type": "turn_context", "payload": ["model": "gpt-6.1-sol"]]),
      tokenCount("2026-11-05T09:02:00Z", 1000, 0, 5, total: (302_000, 280_000, 20)),
    ]
    try codexLines.joined(separator: "\n").write(to: tc.appendingPathComponent("c.jsonl"), atomically: true, encoding: .utf8)
    let tcollector = Collector(environment: [:])
    func tiers(_ d: Dataset) -> [String: UsageRow] {
      Dictionary(uniqueKeysWithValues: d.rows.map { ($0.model + "|" + ($0.tier ?? "-"), $0) })
    }
    var byTier = tiers(tcollector.collect(home: t))
    precondition(byTier.count == 7, "\(byTier.keys.sorted())")
    let fastRow = byTier["claude-opus-5-5|fast"]!
    precondition(fastRow.output == 10 && fastRow.requests == 1 && fastRow.searches == 2)
    precondition(byTier["claude-opus-5-5|us"]!.requests == 1 && byTier["claude-opus-5-5|-"]!.searches == nil)
    precondition(byTier["claude-haiku-5-5|long"]!.cached == 150_000 && byTier["claude-haiku-5-5|-"]!.cached == 50_000)
    let fastLong = byTier["gpt-6.1-sol|fast+long"]!, standard = byTier["gpt-6.1-sol|-"]!
    precondition(fastLong.input == 20_000 && fastLong.cached == 280_000 && fastLong.requests == 1)
    precondition(standard.requests == 2 && standard.input == 2000)
    let hourlyTiers = Set((tcollector.collect(home: t).hourly ?? []).compactMap(\.tier))
    precondition(hourlyTiers == ["fast", "us", "long", "fast+long"] && tcollector.scans == 1)
    print("PASS: speed, inference_geo, web searches, long prompts and Codex fast tier sorted into tiers")

    // pricing.json object form: rates with modifiers, flat prices, and errors that leave the model alone.
    try """
    {"claude-haiku-5-5": {"longContext": {"above": 200000, "input": 3, "output": 3}},
     "claude-opus-5-5": {"rates": [1, 1, 1, 1, 1], "fast": 3},
     "claude-opus-5": {"fast": true}, "claude-sonnet-5-5": {"rates": [1, 1, 1, 1]},
     "usOnlyMultiplier": 1.2, "webSearch": 0.02}
    """.write(to: priceFile, atomically: true, encoding: .utf8)
    let revision = Pricing.revision
    Pricing.load(priceFile)
    precondition(Pricing.fileError?.contains("claude-") == true && Pricing.revision == revision + 1)
    precondition(near(row("claude-opus-5-5", "fast").cost, 15) && near(row("claude-opus-5-5", "us").cost, 6))
    precondition(near(row("claude-opus-5", "fast").cost, 2 * 46.75) && near(row("claude-sonnet-5-5", nil).costParts?.read, 0.1))
    precondition(near(row("claude-opus-5-5", nil, searches: 10).costParts?.search, 0.2))
    // A higher threshold moves the 150K Haiku prompt back to the list price on the next refresh.
    byTier = tiers(tcollector.collect(home: t))
    precondition(tcollector.scans == 2 && byTier["claude-haiku-5-5|long"] == nil && byTier["claude-haiku-5-5|-"]!.requests == 2)
    try #"{"claude-haiku-5-5": {"longContext": null}, "gpt-6.1-sol": {"longContext": {"above": 1}}}"#
      .write(to: priceFile, atomically: true, encoding: .utf8)
    Pricing.load(priceFile)
    precondition(!Pricing.isLong("claude-haiku-5-5", prompt: 10_000_000) && Pricing.isLong("gpt-6.1-sol", prompt: 272_001))
    precondition(Pricing.fileError?.contains("gpt-6.1-sol") == true)
    precondition(tiers(tcollector.collect(home: t))["claude-haiku-5-5|long"] == nil && tcollector.scans == 3)
    // The file Edit prices writes the first time loads back to exactly the bundled prices.
    let seed = root.appendingPathComponent("seed.json"); try Pricing.seedJSON().write(to: seed)
    Pricing.load(seed)
    precondition(Pricing.fileError == nil && Pricing.table == Pricing.bundledTable)
    precondition(Pricing.modifiers == Pricing.bundledModifiers && Pricing.usOnly == 1.1 && Pricing.webSearch == 0.01)
    precondition(tiers(tcollector.collect(home: t))["claude-haiku-5-5|long"] != nil)
    print("PASS: pricing.json modifiers, flat prices, invalid entries, re-sorting tiers, seeded file")

    // Archived Codex sessions, ~/.config/claude, CLAUDE_CONFIG_DIR and CODEX_HOME; a linked folder counts once.
    let f = root.appendingPathComponent("folders")
    let custom = f.appendingPathComponent("custom"), codexHome = f.appendingPathComponent("codex-home")
    for dir in [
      f.appendingPathComponent(".codex/archived_sessions"), f.appendingPathComponent(".config/claude/projects/p"),
      custom.appendingPathComponent("projects/p"), codexHome.appendingPathComponent("sessions"),
    ] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    try FileManager.default.createSymbolicLink(at: f.appendingPathComponent(".claude"), withDestinationURL: custom)
    func session(_ id: String) -> String {
      json(["type": "session_meta", "payload": ["id": id]]) + "\n"
        + json(["type": "turn_context", "payload": ["model": "gpt-6.1-sol"]]) + "\n"
        + tokenCount("2026-11-05T09:00:00Z", 100, 0, 1, total: (100, 0, 1))
    }
    try session("archived").write(
      to: f.appendingPathComponent(".codex/archived_sessions/a.jsonl"), atomically: true, encoding: .utf8)
    try session("home").write(to: codexHome.appendingPathComponent("sessions/h.jsonl"), atomically: true, encoding: .utf8)
    try claude("config", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1]).write(
      to: f.appendingPathComponent(".config/claude/projects/p/x.jsonl"), atomically: true, encoding: .utf8)
    // The broken line counts as skipped once: a folder reached through a link and an environment variable is read once.
    try (claude("custom", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1]) + "\nnot json").write(
      to: custom.appendingPathComponent("projects/p/y.jsonl"), atomically: true, encoding: .utf8)
    let fcollector = Collector(environment: ["CLAUDE_CONFIG_DIR": custom.path, "CODEX_HOME": codexHome.path])
    let found = fcollector.collect(home: f)
    precondition(fcollector.filesRead == 4 && found.skipped == 1, "\(fcollector.filesRead) \(found.skipped)")
    precondition(found.rows.first { $0.provider == "gpt" }!.requests == 2)
    precondition(found.rows.first { $0.provider == "claude" }!.requests == 2)
    let plainHome = Collector(environment: [:]).collect(home: f)
    precondition(plainHome.rows.first { $0.provider == "gpt" }!.requests == 1)
    precondition(plainHome.rows.first { $0.provider == "claude" }!.requests == 2)
    print("PASS: archived Codex sessions, ~/.config/claude, CLAUDE_CONFIG_DIR, CODEX_HOME, linked folders once")

    // Session folders from the gear menu: a config folder is read through its projects, a plain folder whole, and
    // a folder EJAJ already reads (here ~/.claude, a link to custom) counts once.
    let sf = root.appendingPathComponent("added"), sfHome = sf.appendingPathComponent("home")
    let configFolder = sf.appendingPathComponent("ChatCut/claude"), plainFolder = sf.appendingPathComponent("plain")
    for dir in [configFolder.appendingPathComponent("projects/p"), plainFolder.appendingPathComponent("p"), sfHome] {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    try claude("cfg", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1]).write(
      to: configFolder.appendingPathComponent("projects/p/a.jsonl"), atomically: true, encoding: .utf8)
    // Outside projects, so a config folder never reads it.
    try claude("stray", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1]).write(
      to: configFolder.appendingPathComponent("history.jsonl"), atomically: true, encoding: .utf8)
    try claude("plain", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1]).write(
      to: plainFolder.appendingPathComponent("p/b.jsonl"), atomically: true, encoding: .utf8)
    let sfCollector = Collector(environment: [:])
    precondition(sfCollector.collect(home: sfHome).rows.isEmpty)
    let addedRows = sfCollector.collect(home: sfHome, claudeFolders: [configFolder.path, plainFolder.path, ""])
    precondition(addedRows.rows.first { $0.provider == "claude" }?.requests == 2 && sfCollector.filesRead == 2)
    precondition(addedRows.folderLogs == [configFolder.path: 1, plainFolder.path: 1])
    // The folder holding a hidden .claude counts as that config folder; an empty folder gives 0 logs, a missing one
    // none, also when nothing else changed and the scan comes from the cache.
    let parent = sf.appendingPathComponent("parent"), empty = sf.appendingPathComponent("empty")
    try FileManager.default.createDirectory(
      at: parent.appendingPathComponent(".claude/projects/p"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    try claude("hidden", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1]).write(
      to: parent.appendingPathComponent(".claude/projects/p/c.jsonl"), atomically: true, encoding: .utf8)
    precondition(Collector.claudeLogRoot(parent.path).path == parent.appendingPathComponent(".claude/projects").path)
    let hidden = sfCollector.collect(home: sfHome, claudeFolders: [parent.path])
    precondition(hidden.rows.first { $0.provider == "claude" }?.requests == 1 && hidden.folderLogs == [parent.path: 1])
    let gone = sf.appendingPathComponent("gone").path
    let statuses = sfCollector.collect(home: sfHome, claudeFolders: [parent.path, empty.path, gone]).folderLogs
    precondition(statuses == [parent.path: 1, empty.path: 0], "\(String(describing: statuses))")
    // An empty path would read the working folder.
    precondition(sfCollector.roots(home: sfHome, claudeFolders: [""]).claude.count == 2)
    precondition(sfCollector.collect(home: sfHome).rows.isEmpty)
    let homePath = "/Users/someone"
    for broad in ["/", "/Users", homePath, homePath + "/", "/Volumes", "/Volumes/Backup", "/System", "/Library",
      homePath + "/Library", homePath + "/Library/Application Support"] {
      precondition(tooBroadForSessions(broad, home: homePath), broad)
    }
    for fine in [homePath + "/.claude", homePath + "/Library/Application Support/ChatCut", "/Volumes/Backup/claude",
      homePath + "/projects"] {
      precondition(!tooBroadForSessions(fine, home: homePath), fine)
    }
    // A typed path: ~ expanded, checked, and what the search finds where apps keep their Claude config.
    precondition(normalizedFolder("  ~/x/../y/ ") == NSHomeDirectory() + "/y")
    let realHome = FileManager.default.homeDirectoryForCurrentUser.path
    precondition(sessionFolderProblem("", home: realHome, added: [])?.hasPrefix("Type the folder's path") == true)
    // A relative path that exists from the working folder is still refused: the app's working folder is /.
    let cwd = FileManager.default.currentDirectoryPath
    FileManager.default.changeCurrentDirectoryPath(sf.path)
    precondition(sessionFolderProblem("ChatCut", home: realHome, added: [])?.hasPrefix("Type the whole path") == true)
    FileManager.default.changeCurrentDirectoryPath(cwd)
    precondition(sessionFolderProblem(sf.appendingPathComponent("nope").path, home: realHome, added: []) != nil)
    precondition(
      sessionFolderProblem(configFolder.appendingPathComponent("history.jsonl").path, home: realHome, added: []) != nil)
    precondition(sessionFolderProblem(realHome, home: realHome, added: []) != nil)
    precondition(sessionFolderProblem(configFolder.path, home: realHome, added: [configFolder.path]) != nil)
    precondition(sessionFolderProblem(configFolder.path, home: realHome, added: []) == nil)
    let fh = sf.appendingPathComponent("findhome")
    let session = json(["sessionId": "s1", "timestamp": "2026-11-05T09:00:00Z", "message": ["id": "m"]]) + "\n"
    let places = [
      ".claude/projects/p", ".chatcut/projects/p", ".tool/claude/projects/p",
      "Library/Application Support/ChatCut/.claude/projects/p",
      "Library/Application Support/Deep/a/b/projects/p", "Library/Application Support/Named/claude-code/projects/p",
      ".config/other/projects/p", "Library/Application Support/NotClaude/projects/p",
      "Library/Application Support/com.apple.private/projects/p",
    ]
    for place in places {
      let dir = fh.appendingPathComponent(place)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try (place.contains("NotClaude") ? "{\"other\": 1}\n" : session).write(
        to: dir.appendingPathComponent("a.jsonl"), atomically: true, encoding: .utf8)
    }
    try session.write(to: fh.appendingPathComponent(".chatcut/projects/p/b.jsonl"), atomically: true, encoding: .utf8)
    let skip: Set<String> = [Collector.resolved(fh.appendingPathComponent(".claude/projects")).path]
    let foundFolders = findSessionFolders(home: fh, skip: skip)
    // Deep/a/b is only reachable by listing the app's folder, which the search never does.
    let expected = [".chatcut", ".tool/claude", ".config/other", "Library/Application Support/ChatCut/.claude",
      "Library/Application Support/Named/claude-code"].map { Collector.resolved(fh.appendingPathComponent($0)).path }
    precondition(
      Set(foundFolders.map { Collector.resolved(URL(fileURLWithPath: $0.path)).path }) == Set(expected),
      "\(foundFolders.map(\.path))")
    precondition(foundFolders.first { $0.path.hasSuffix(".chatcut") }?.logs == 2)
    precondition(foundFolders.count == expected.count, "\(foundFolders.map(\.path))")
    // Renamed projects: a hash folder gets a name, two projects renamed alike are one, an empty name is no rename.
    func usage(_ id: String, _ project: String, output: Int) -> SessionUsage {
      let row = UsageRow(date: "2026-11-05", provider: "claude", model: "claude-opus-5-5", source: "Claude Code",
        output: output, requests: 1)
      return SessionUsage(provider: "claude", session: id, project: project, start: Date(), end: Date(), rows: [row])
    }
    let named = renamingProjects(
      [usage("a", "3f9c1e7b2a", output: 100), usage("b", "8d2e4c6f1b", output: 200), usage("c", "ejaj", output: 400)],
      ["3f9c1e7b2a": "ChatCut", "8d2e4c6f1b": "ChatCut", "ejaj": ""])
    precondition(named.map(\.project) == ["ChatCut", "ChatCut", "ejaj"] && named[2].originalProject == nil)
    let renamedProjects = totalsByProject(totalsBySession(named, from: nil, through: "2026-12-31", provider: "all"))
    precondition(renamedProjects.map(\.name) == ["ejaj", "ChatCut"], "\(renamedProjects.map(\.name))")
    precondition(renamedProjects[1].originals == ["3f9c1e7b2a", "8d2e4c6f1b"] && renamedProjects[1].tokens == 300)
    precondition(renamingProjects(named, ["3f9c1e7b2a": "Video"]).map(\.project) == ["Video", "8d2e4c6f1b", "ejaj"])
    // Renaming or restoring a merged project changes every found name in it, also those without sessions in range.
    let merged = ["3f9c1e7b2a": "ChatCut", "8d2e4c6f1b": "ChatCut", "other": "Other"]
    let video = projectRename(merged, name: "ChatCut", originals: ["8d2e4c6f1b"], to: "  Video ")
    precondition(
      video.name == "Video" && video.names == ["3f9c1e7b2a": "Video", "8d2e4c6f1b": "Video", "other": "Other"])
    let restoredNames = projectRename(merged, name: "ChatCut", originals: ["8d2e4c6f1b"], to: "")
    precondition(restoredNames.name == "8d2e4c6f1b" && restoredNames.names == ["other": "Other"])
    let same = projectRename([:], name: "ejaj", originals: ["ejaj"], to: "ejaj")
    precondition(same.name == "ejaj" && same.names.isEmpty)
    let twice = Collector(environment: [:]).collect(
      home: f, claudeFolders: [custom.path, f.appendingPathComponent(".claude/projects").path])
    precondition(twice.rows.first { $0.provider == "claude" }!.requests == 2 && twice.skipped == 1)
    print(
      "PASS: session folders from the gear menu, config folders through projects (hidden too), logs per folder,"
        + " known folders once, broad folders, typed paths, the folder search, renamed projects")

    // Codex writes thread_settings_applied before each turn, and builds before 0.163 skip the first turn.
    // A log starts in its first snapshot's tier; a spawned subagent runs in its parent's tier when it was spawned.
    let s = root.appendingPathComponent("spawn"), sc = s.appendingPathComponent(".codex/sessions")
    try FileManager.default.createDirectory(at: sc, withIntermediateDirectories: true)
    func sessionMeta(_ id: String, _ ts: String, parent: String? = nil) -> String {
      var p: [String: Any] = ["id": id]
      if let parent { p["parent_thread_id"] = parent }
      return json(["timestamp": ts, "type": "session_meta", "payload": p])
    }
    func settings(_ ts: String, _ tier: String) -> String {
      json([
        "timestamp": ts, "type": "event_msg",
        "payload": ["type": "thread_settings_applied", "thread_settings": ["service_tier": tier]],
      ])
    }
    let context = json(["type": "turn_context", "payload": ["model": "gpt-6.1-sol"]])
    func one(_ ts: String) -> String { tokenCount(ts, 100, 0, 1, total: (100, 0, 1)) }
    let spawnLogs: [String: [String]] = [
      // Turn 1 runs before the first snapshot, turn 2 after it, turn 3 after a switch back to the standard tier.
      "parent": [
        sessionMeta("parent", "2026-11-05T09:00:00Z"), context, one("2026-11-05T09:01:00Z"),
        settings("2026-11-05T09:05:00Z", "priority"), tokenCount("2026-11-05T09:06:00Z", 100, 0, 1, total: (200, 0, 2)),
        settings("2026-11-05T09:10:00Z", "default"), tokenCount("2026-11-05T09:11:00Z", 100, 0, 1, total: (300, 0, 3)),
      ],
      // Spawned during the parent's first turn, before its first snapshot.
      "early": [sessionMeta("early", "2026-11-05T09:02:00Z", parent: "parent"), context, one("2026-11-05T09:03:00Z")],
      // Spawned after the parent switched back.
      "late": [sessionMeta("late", "2026-11-05T09:12:00Z", parent: "parent"), context, one("2026-11-05T09:13:00Z")],
      // A subagent of a subagent follows the chain up.
      "nested": [sessionMeta("nested", "2026-11-05T09:04:00Z", parent: "early"), context, one("2026-11-05T09:04:30Z")],
      // Neither a snapshot nor a parent.
      "alone": [sessionMeta("alone", "2026-11-05T09:00:00Z"), context, one("2026-11-05T09:01:00Z")],
    ]
    for (name, content) in spawnLogs {
      try content.joined(separator: "\n").write(
        to: sc.appendingPathComponent(name + ".jsonl"), atomically: true, encoding: .utf8)
    }
    let spawned = Collector(environment: [:]).collect(home: s).rows
    let fastRequests = spawned.filter { $0.tier == "fast" }.reduce(0) { $0 + $1.requests }
    let listRequests = spawned.filter { $0.tier == nil }.reduce(0) { $0 + $1.requests }
    // Fast: parent turns 1 and 2, early, nested. Standard: parent turn 3, late, alone.
    precondition(fastRequests == 4 && listRequests == 3, "fast \(fastRequests), standard \(listRequests)")
    print("PASS: Codex start tier from the first snapshot, subagents in their parent's tier at spawn")

    // Review probes: prompt sizes, merged flags, the tier kept across turns, CLAUDE_CONFIG_DIR on its own.
    let q = root.appendingPathComponent("probe"), qc = q.appendingPathComponent(".codex/sessions")
    let qp = q.appendingPathComponent(".claude/projects/p")
    try FileManager.default.createDirectory(at: qc, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: qp, withIntermediateDirectories: true)
    try [
      // Cache writes count toward Haiku's prompt; the winning copy of a stream lacks the flags the first one had.
      claude("w", "claude-haiku-5-5", ["input_tokens": 5, "cache_creation_input_tokens": 120_000, "output_tokens": 1]),
      claude("s", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1, "speed": "fast", "inference_geo": "us"]),
      claude("s", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 10]),
    ].joined(separator: "\n").write(to: qp.appendingPathComponent("s.jsonl"), atomically: true, encoding: .utf8)
    try [
      json(["type": "session_meta", "payload": ["id": "probe"]]),
      json(["type": "turn_context", "payload": ["model": "gpt-6.1-sol", "service_tier": "fast"]]),
      tokenCount("2026-11-05T09:00:00Z", 1000, 0, 5, total: (1000, 0, 5)),
      json(["type": "turn_context", "payload": ["model": "gpt-6.1-sol"]]),
      tokenCount("2026-11-05T09:01:00Z", 1000, 0, 5, total: (2000, 0, 10)),
      // The totals grew by 400K, but the last request's own prompt was 100K: not a long prompt.
      tokenCount("2026-11-05T09:02:00Z", 100_000, 0, 5, total: (402_000, 0, 15)),
    ].joined(separator: "\n").write(to: qc.appendingPathComponent("c.jsonl"), atomically: true, encoding: .utf8)
    let probe = tiers(Collector(environment: [:]).collect(home: q))
    precondition(probe["claude-haiku-5-5|long"]?.requests == 1, "\(probe.keys.sorted())")
    precondition(probe["claude-opus-5-5|fast+us"]?.output == 10, "\(probe.keys.sorted())")
    precondition(probe["gpt-6.1-sol|fast+long"] == nil && probe["gpt-6.1-sol|fast"]?.requests == 3, "\(probe.keys.sorted())")
    let e = root.appendingPathComponent("envonly"), ecustom = e.appendingPathComponent("custom")
    try FileManager.default.createDirectory(
      at: ecustom.appendingPathComponent("projects/p"), withIntermediateDirectories: true)
    try claude("env", "claude-opus-5-5", ["input_tokens": 1, "output_tokens": 1]).write(
      to: ecustom.appendingPathComponent("projects/p/z.jsonl"), atomically: true, encoding: .utf8)
    let envOnly = Collector(environment: ["CLAUDE_CONFIG_DIR": ecustom.path]).collect(home: e.appendingPathComponent("home"))
    precondition(envOnly.rows.first { $0.provider == "claude" }?.requests == 1)
    print("PASS: prompt sizes with cache writes and last requests, merged stream flags, CLAUDE_CONFIG_DIR alone")

    // Fast prices per family, cache writes under OpenAI's long context, and the "over" boundaries.
    let missing = root.appendingPathComponent("missing.json")
    Pricing.load(missing)
    precondition(near(row("gpt-6.1-sol", "fast", provider: "gpt").costParts?.output, 20))
    precondition(near(row("gpt-5.6-sol", "fast", provider: "gpt").costParts?.input, 8))
    precondition(near(row("claude-opus-4-8", "fast").cost, 2 * 46.75))
    precondition(near(row("gpt-6.1-sol", "long", provider: "gpt").costParts?.write, 13))
    precondition(!Pricing.isLong("claude-haiku-5-5", prompt: 100_000) && Pricing.isLong("claude-haiku-5-5", prompt: 100_001))
    precondition(!Pricing.isLong("gpt-6.1-sol", prompt: 272_000) && Pricing.isLong("gpt-6.1-sol", prompt: 272_001))
    // Removing an override from pricing.json takes it away on the next load.
    try #"{"claude-opus-5-5": {"fast": 3}, "usOnlyMultiplier": 1.5, "webSearch": 1}"#
      .write(to: priceFile, atomically: true, encoding: .utf8)
    Pricing.load(priceFile)
    precondition(near(row("claude-opus-5-5", "fast").cost, 111.6) && Pricing.usOnly == 1.5 && Pricing.webSearch == 1)
    Pricing.load(missing)
    precondition(near(row("claude-opus-5-5", "fast").cost, 74.4) && Pricing.usOnly == 1.1 && Pricing.webSearch == 0.01)
    // Every broken entry is named and leaves its model, or the flat price, as bundled.
    try """
    {"claude-opus-5-5": {"fast": 3, "rates": [1, 1, 1, 1]}, "claude-opus-5": [true, 0.5, 6.25, 25, 10],
     "claude-fable-5": [-1, 1, 12.5, 50, 20],
     "claude-haiku-5-5": {"longContext": {"above": 1, "input": 2, "output": 2, "cacheRead": 2}},
     "claude-sonnet-5": [{"from": "2026-01-01", "rates": [1, 1, 1, 1, 1]}, {"from": "bad", "rates": [1, 1, 1, 1, 1]}],
     "usOnlyMultiplier": 0, "webSearch": "free"}
    """.write(to: priceFile, atomically: true, encoding: .utf8)
    Pricing.load(priceFile)
    for name in [
      "claude-opus-5-5", "claude-opus-5", "claude-fable-5", "claude-haiku-5-5", "claude-sonnet-5", "usOnlyMultiplier",
      "webSearch",
    ] { precondition(Pricing.fileError?.contains(name) == true, "\(name): \(Pricing.fileError ?? "nil")") }
    precondition(near(row("claude-opus-5-5", "fast").cost, 74.4) && near(row("claude-opus-5", nil).cost, 46.75))
    precondition(near(row("claude-fable-5", nil).costParts?.input, 10) && Pricing.isLong("claude-haiku-5-5", prompt: 100_001))
    precondition(near(row("claude-sonnet-5", nil).costParts?.input, 2) && Pricing.usOnly == 1.1 && Pricing.webSearch == 0.01)
    Pricing.load(missing)
    // Edit prices writes the modifiers and the flat prices, not only the rates.
    let seedObject = try JSONSerialization.jsonObject(with: Pricing.seedJSON()) as! [String: Any]
    let haikuSeed = seedObject["claude-haiku-5-5"] as? [String: Any]
    precondition((haikuSeed?["longContext"] as? [String: Any])?["above"] as? Int == 100_000)
    precondition((seedObject["claude-opus-5-5"] as? [String: Any])?["fast"] as? Double == 2)
    precondition(seedObject["usOnlyMultiplier"] as? Double == 1.1 && seedObject["webSearch"] as? Double == 0.01)
    precondition(seedObject["claude-fable-5-1"] is [Any])
    print("PASS: fast prices per family, boundaries, overrides removed on reload, every broken entry named, seed shape")

    // A row saved by 1.8 has no tier or searches and keeps its price.
    let oldRow = try JSONDecoder().decode(
      UsageRow.self,
      from: Data(
        #"{"date":"2026-11-01","provider":"claude","model":"claude-opus-5-5","source":"Claude Code","input":1000000,"cached":0,"write":0,"write1h":0,"output":0,"requests":1}"#
          .utf8))
    precondition(oldRow.tier == nil && oldRow.searches == nil && near(oldRow.cost, 4))
    // Shares keep a decimal below 10 %, and tiny ones read "<0.1 %".
    precondition(share(1, of: 10_000) == "<0.1 %" && share(994, of: 10_000) == "9.9 %" && share(999, of: 10_000) == "10 %")
    precondition(share(0, of: 10) == "0 %" && share(5, of: 0) == "")
    let details = tokenDetails(Breakdown(input: 1, write: 0, read: 9_999, output: 0, searches: 1))
    precondition(details.map { $0.0 } == ["Input", "Cache write", "Cache read", "Output", "Web search"])
    precondition(details[0].1 == "1 · <0.1 %" && details[2].1 == "9,999 · 100 %" && details[4].1 == "1 search")
    let costLines = costDetails(Breakdown(cost: CostParts(input: 1, write: 2, read: 3, output: 4)), { String($0) })
    precondition(costLines.map { $0.1 } == ["1.0", "2.0", "3.0", "4.0"])
    print("PASS: rows saved by 1.8, share formatting, card details")

    // Count from: a day of use after 30 or more idle days can start the history. This Mac's own gaps: one
    // test session on 1 Oct 2025, regular use from 28 Apr 2026, and 37 idle days before 3 Jul 2026.
    func day(_ date: String, _ provider: String = "gpt") -> UsageRow {
      UsageRow(date: date, provider: provider, model: "gpt-5.5", source: "test", input: 1)
    }
    let history = ["2025-10-01", "2026-04-28", "2026-05-18", "2026-05-26", "2026-07-03"].map { day($0) }
    precondition(
      restarts(history) == [Restart(day: "2026-04-28", idle: 208), Restart(day: "2026-07-03", idle: 37)])
    precondition(restarts(history, minIdle: 38) == [Restart(day: "2026-04-28", idle: 208)])
    // 30 idle days count, 29 don't. Across the October clock change a day is still a day.
    precondition(restarts([day("2026-09-30"), day("2026-10-31")]) == [Restart(day: "2026-10-31", idle: 30)])
    precondition(restarts([day("2026-10-01"), day("2026-10-31")]).isEmpty)
    // Two providers on one day and an unsorted history give the same days.
    precondition(restarts([day("2026-07-03"), day("2026-04-28", "claude"), day("2026-04-28")]).map(\.day) == ["2026-07-03"])
    precondition(restarts([]).isEmpty && restarts([day("2026-11-06")]).isEmpty)
    precondition(counted(history, from: "2026-04-28").map(\.date) == Array(history.map(\.date).dropFirst()))
    precondition(counted(history, from: nil).count == 5 && counted(history, from: "2026-12-01").isEmpty)
    print("PASS: Count from days after 30 idle days, days left out before it")
    try planTests()
  }
  static func planTests() throws {
    let usage = Data(
      #"""
      {"five_hour": {"utilization": 32.0, "resets_at": "2026-11-06T17:09:59.555Z"},
       "seven_day": {"utilization": 76, "resets_at": "2026-11-07T05:59:59+00:00"},
       "seven_day_opus": null, "seven_day_sonnet": {"utilization": 140, "resets_at": null},
       "model_scoped": [{"display_name": "Fable", "utilization": 68.5, "resets_at": "2026-11-07T05:59:59.555Z"},
                        {"display_name": "Broken", "utilization": true}]}
      """#.utf8)
    let limits = parsePlanLimits(usage)!
    precondition(limits.fiveHour?.used == 32 && limits.weekly?.used == 76)
    precondition(limits.fiveHour?.resetsAt == isoDate("2026-11-06T17:09:59.555Z") && limits.fiveHour?.resetsAt != nil)
    precondition(limits.weekly?.resetsAt == Date(timeIntervalSince1970: 1_794_031_199))
    // Booleans aren't numbers, null windows are skipped, values are clamped to 0...100.
    precondition(limits.models.map(\.label) == ["Fable", "Sonnet"] && limits.models[1].used == 100)
    precondition(limits.models[0].used == 68.5 && limits.models[1].resetsAt == nil)
    precondition(parsePlanLimits(Data(#"{"five_hour": null, "seven_day": null}"#.utf8)) == nil)
    precondition(parsePlanLimits(Data("[]".utf8)) == nil && parsePlanLimits(Data("nope".utf8)) == nil)
    // Only an all-null answer means "no plan". A shape EJAJ doesn't know is a failure, which keeps the old numbers.
    precondition(parsePlanUsage(usage) == .limits(limits))
    precondition(parsePlanUsage(Data(#"{"five_hour": null, "seven_day": null}"#.utf8)) == .noPlan)
    for odd in [#"{"fiveHour": {"utilization": 3}}"#, #"{"five_hour": {"utilization": "3"}, "seven_day": null}"#,
      #"{"five_hour": null}"#, "[]", "<html>"]
    {
      precondition(parsePlanUsage(Data(odd.utf8)) == .unexpected, odd)
    }
    // The top bar warns when there is no login, or a failed read with no numbers behind it. A hiccup stays quiet.
    precondition(planNotice(.signedOut, hasLimits: false)?.signIn == true)
    precondition(planNotice(.signedOut, hasLimits: true)?.signIn == true)
    precondition(planNotice(.failed("Usage returned HTTP 500"), hasLimits: false)?.detail == "Usage returned HTTP 500")
    precondition(planNotice(.failed("Usage returned HTTP 500"), hasLimits: false)?.signIn == false)
    precondition(planNotice(.failed("Usage returned HTTP 500"), hasLimits: true) == nil)
    for quiet in [PlanState.loading, .ok, .notSubscription] { precondition(planNotice(quiet, hasLimits: false) == nil) }
    precondition(claudeLoginScript().hasPrefix("#!/bin/zsh -l\n") && claudeLoginScript().contains("claude auth login"))
    print("PASS: sign-in notice")
    // One window is enough: a plan with only the 5-hour or only the weekly window still shows it.
    let onlyFive = parsePlanLimits(Data(#"{"five_hour": {"utilization": 10}, "seven_day": null}"#.utf8))!
    precondition(onlyFive.fiveHour?.used == 10 && onlyFive.weekly == nil)
    let onlyWeek = parsePlanLimits(Data(#"{"five_hour": null, "seven_day": {"utilization": 20}}"#.utf8))!
    precondition(onlyWeek.weekly?.used == 20 && onlyWeek.fiveHour == nil)
    // model_scoped wins over the older per-model keys, and values below 0 clamp to 0.
    let scopedJSON =
      #"{"seven_day": {"utilization": -3}, "seven_day_sonnet": {"utilization": 50},"#
      + #" "model_scoped": [{"display_name": "Sonnet", "utilization": 5}]}"#
    let scoped = parsePlanLimits(Data(scopedJSON.utf8))!
    precondition(scoped.models.map(\.label) == ["Sonnet"] && scoped.models[0].used == 5 && scoped.weekly?.used == 0)
    // The shape the endpoint returned on 6 Nov 2026: per-model limits only in "limits", microsecond timestamps.
    let real = parsePlanLimits(
      Data(
        #"""
        {"five_hour": {"utilization": 38.0, "resets_at": "2026-11-06T17:10:00.213324+00:00"},
         "seven_day": {"utilization": 77.0, "resets_at": "2026-11-07T06:00:00.213343+00:00"},
         "seven_day_opus": null, "seven_day_sonnet": null,
         "limits": [
          {"kind": "session", "percent": 38, "resets_at": "2026-11-06T17:10:00.213324+00:00", "scope": null},
          {"kind": "weekly_all", "percent": 77, "resets_at": "2026-11-07T06:00:00.213343+00:00", "scope": null},
          {"kind": "weekly_scoped", "percent": 68, "resets_at": "2026-11-07T06:00:00.213483+00:00",
           "scope": {"model": {"id": null, "display_name": "Fable"}, "surface": null}},
          {"kind": "weekly_scoped", "percent": 5, "scope": {"model": null, "surface": "cowork"}}]}
        """#.utf8))!
    precondition(real.fiveHour?.used == 38 && real.weekly?.used == 77)
    precondition(real.models.map(\.label) == ["Fable"] && real.models[0].used == 68)
    precondition(real.weekly?.resetsAt.map { abs($0.timeIntervalSince1970 - 1_794_031_200.213) < 0.001 } == true)
    // A week that resets in 24 hours is 6/7 through; 60 % used by then projects to 70 %.
    let reset = Date(timeIntervalSince1970: 1_794_031_199)
    precondition(abs(weekElapsed(resetsAt: reset, now: reset.addingTimeInterval(-86_400)) - 6.0 / 7) < 1e-9)
    precondition(abs(weekProjection(used: 60, resetsAt: reset, now: reset.addingTimeInterval(-86_400))! - 70) < 1e-9)
    precondition(weekElapsed(resetsAt: reset, now: reset.addingTimeInterval(-700_000)) == 0)
    precondition(weekElapsed(resetsAt: reset, now: reset.addingTimeInterval(10)) == 1)
    // Under 12 hours into the week there is no projection; at exactly 12 there is.
    precondition(weekProjection(used: 5, resetsAt: reset, now: reset.addingTimeInterval(-604_800 + 43_000)) == nil)
    precondition(weekProjection(used: 5, resetsAt: reset, now: reset.addingTimeInterval(-604_800 + 43_200)) != nil)
    // Runs out: a day into the week with 50 % used runs out 2 days in; 10 % a day in lasts to the reset.
    let dayIn = reset.addingTimeInterval(-604_800 + 86_400)
    precondition(weekRunsOut(used: 50, resetsAt: reset, now: dayIn) == reset.addingTimeInterval(-604_800 + 172_800))
    precondition(weekRunsOut(used: 10, resetsAt: reset, now: dayIn) == nil)
    precondition(weekRunsOut(used: 0, resetsAt: reset, now: dayIn) == nil)
    precondition(weekRunsOut(used: 90, resetsAt: reset, now: reset.addingTimeInterval(-604_800 + 3_600)) == nil)
    // Forecasts. A 5-hour window resetting at 15:00, read from 12:00 on.
    do {
      let t0 = Date(timeIntervalSince1970: 1_800_000_000), reset5 = t0.addingTimeInterval(3 * 3600)
      let resetW = t0.addingTimeInterval(3 * 86_400)
      func limits(_ five: Double, _ week: Double) -> PlanLimits {
        PlanLimits(
          fiveHour: PlanWindow(label: "5-hour", used: five, resetsAt: reset5),
          weekly: PlanWindow(label: "Weekly", used: week, resetsAt: resetW))
      }
      // Readings 5 minutes apart: 20 % -> 50 % in 30 minutes is 60 points an hour.
      var samples: [PlanSample] = []
      for i in 0...6 { samples = addPlanSample(samples, limits(20 + Double(i) * 5, 40), at: t0.addingTimeInterval(Double(i) * 300)) }
      precondition(samples.count == 7)
      // A forced read 2 minutes later replaces the last one; readings over 7 days old are dropped.
      let crowded = addPlanSample(samples, limits(51, 40), at: t0.addingTimeInterval(1_920))
      precondition(crowded.count == 7 && crowded.last?.five == 51)
      precondition(addPlanSample(samples, limits(0, 0), at: t0.addingTimeInterval(90_000)).count == 8)
      precondition(addPlanSample(samples, limits(0, 0), at: t0.addingTimeInterval(700_000)).count == 1)
      let now = t0.addingTimeInterval(1_800)
      let five = fiveHourForecast(PlanWindow(label: "5-hour", used: 50, resetsAt: reset5), samples: samples, now: now)!
      precondition(five.basis == .recent && five.runsOut == now.addingTimeInterval(3_000))
      // Idle for the last 45 minutes: it lasts, and ends where it is.
      let idle = (0...9).reduce([PlanSample]()) { addPlanSample($0, limits(50, 40), at: t0.addingTimeInterval(Double($1) * 300)) }
      let calm = fiveHourForecast(PlanWindow(label: "5-hour", used: 50, resetsAt: reset5), samples: idle, now: t0.addingTimeInterval(2_700))!
      precondition(calm.runsOut == nil && calm.atReset == 50)
      // Readings of an earlier window don't count: without fresh ones it goes by the window, 2.5 h in at 40 % (16 an hour).
      let old = samples.map { s -> PlanSample in var s = s; s.fiveReset = reset5.addingTimeInterval(-18_000); return s }
      let byWindow = fiveHourForecast(PlanWindow(label: "5-hour", used: 40, resetsAt: reset5), samples: old, now: now)!
      precondition(byWindow.basis == .window && byWindow.runsOut == nil && abs(byWindow.atReset - 80) < 1e-9)
      // Under 15 minutes into a window there is no forecast; at 100 % it has run out.
      let fresh = PlanWindow(label: "5-hour", used: 5, resetsAt: t0.addingTimeInterval(18_000 - 600))
      precondition(fiveHourForecast(fresh, samples: [], now: t0) == nil)
      precondition(fiveHourForecast(PlanWindow(label: "5-hour", used: 100, resetsAt: reset5), samples: [], now: t0)?.runsOut == t0)
      // The week: 4 days in at 40 % (10 a day) lasts to the reset at 70 %. A 24-hour pace of 1 point an hour runs it
      // out after 60 more hours, before the reset 72 hours away, so the faster recent pace wins.
      let week = PlanWindow(label: "Weekly", used: 40, resetsAt: resetW)
      let slow = weeklyForecast(week, samples: [], now: t0)!
      precondition(slow.basis == .window && slow.runsOut == nil && abs(slow.atReset - 70) < 1e-6)
      let day = [PlanSample(at: t0.addingTimeInterval(-14_400), week: 36, weekReset: resetW)]
      let fast = weeklyForecast(week, samples: day, now: t0)!
      precondition(fast.basis == .recent && fast.runsOut == t0.addingTimeInterval(60 * 3600))
      // Under 3 hours of readings don't count for the week.
      let short = [PlanSample(at: t0.addingTimeInterval(-3_600), week: 30, weekReset: resetW)]
      precondition(weeklyForecast(week, samples: short, now: t0)?.basis == .window)
      // Readings are kept 7 days now, but one from 30 hours ago still doesn't set the 24-hour pace.
      let dayOld = [PlanSample(at: t0.addingTimeInterval(-108_000), week: 20, weekReset: resetW)]
      precondition(weeklyForecast(week, samples: dayOld, now: t0)?.basis == .window)
      precondition(untilText(1_500) == "25 min" && untilText(4_200) == "1 h 10 min" && untilText(7_200) == "2 h")
      precondition(untilText(187_200) == "2 d 4 h" && untilText(10) == "1 min")
      let hhmm = { (d: Date) in String(Int(d.timeIntervalSince(t0) / 60)) }
      let w50 = PlanWindow(label: "5-hour", used: 50, resetsAt: reset5)
      precondition(limitText(w50, five, now: now, time: hhmm) == ("Dôjde ~80, o 50 min. Reset až 180.", .runsOut))
      precondition(limitText(w50, calm, now: now, time: hhmm).mood == .lasts && limitText(w50, calm, now: now, time: hhmm).text.hasSuffix("~50 %."))
      precondition(limitText(PlanWindow(label: "5-hour", used: 100, resetsAt: reset5), nil, now: now, time: hhmm).mood == .out)
      precondition(limitText(w50, nil, now: now, time: hhmm).mood == .unknown && limitText(w50, nil, now: reset5, time: hhmm).mood == .unknown)
      // Runs out in 50 minutes: no warning yet. 10 minutes later at 60 %, 40 minutes are left, still none; at 80 %
      // with 20 minutes left it warns once for this window.
      precondition(fiveHourNotice(five, now: now, log: NoticeLog(), time: hhmm) == nil)
      let soon = limitForecast(used: 80, resetsAt: reset5, now: now, pace: 60, basis: .recent)
      let warn = fiveHourNotice(soon, now: now, log: NoticeLog(), time: hhmm)!
      precondition(warn.title == "Session limit dôjde ~50" && warn.body.contains("asi 20 min"))
      precondition(fiveHourNotice(soon, now: now, log: noted(warn, in: NoticeLog()), time: hhmm) == nil)
      // Twenty session warnings don't push a week's key out of the log.
      var crowdedLog = noted(Notice(kind: .week("123|pace"), title: "", body: ""), in: NoticeLog())
      for i in 0..<20 { crowdedLog = noted(Notice(kind: .week("five|\(i)"), title: "", body: ""), in: crowdedLog) }
      precondition(crowdedLog.week.contains("123|pace") && crowdedLog.week.count == 7 && crowdedLog.week.last == "five|19")
      // The week warning follows the banner's forecast when it is given one.
      let early = t0.addingTimeInterval(7_200)
      let paced = weekNotice(used: 60, resetsAt: resetW, now: t0, log: NoticeLog(), runsOut: early, time: hhmm)!
      precondition(paced.body.contains("okolo 120,"))
      // A reading over 45 minutes old doesn't set the session pace; it goes by the window instead.
      let stale = [PlanSample(at: now.addingTimeInterval(-3_000), five: 10, fiveReset: reset5)]
      precondition(fiveHourForecast(w50, samples: stale, now: now)?.basis == .window)
      // Readings under 10 minutes apart don't either.
      let close = [PlanSample(at: now.addingTimeInterval(-300), five: 45, fiveReset: reset5)]
      precondition(fiveHourForecast(w50, samples: close, now: now)?.basis == .window)
    }
    // Capacity. Readings every 5 minutes from 10:00 to 13:00 (Bratislava, so a whole UTC hour too): the week goes
    // 40 -> 42 -> 45 -> 46; the session goes 30 -> 50, resets at 11:30, then 10 -> 30, so its 11:00 hour doesn't count.
    do {
      let ten = bratislava.date(bySettingHour: 10, minute: 0, second: 0, of: dayFormatter.date(from: "2026-11-20")!)!
      let weekReset = ten.addingTimeInterval(3 * 86_400)
      var samples: [PlanSample] = []
      for i in 0...36 {
        let at = ten.addingTimeInterval(Double(i) * 300 + 20)
        let week: Double = i < 12 ? 40 : i < 24 ? 42 : i < 36 ? 45 : 46
        let five: Double = i < 12 ? 30 : i < 18 ? 50 : i < 24 ? 0 : i < 36 ? 10 : 30
        let fiveReset = i < 18 ? ten.addingTimeInterval(5_400) : ten.addingTimeInterval(5_400 + 18_000)
        samples.append(PlanSample(at: at, five: five, fiveReset: fiveReset, week: week, weekReset: weekReset))
      }
      func row(_ hour: Int, _ provider: String, output: Int, cached: Int) -> UsageRow {
        UsageRow(
          date: "2026-11-20", provider: provider, model: "m", source: "s", cached: cached, output: output, hour: hour)
      }
      let hourly = [
        row(10, "claude", output: 100, cached: 900), row(11, "claude", output: 200, cached: 1_800),
        row(12, "claude", output: 50, cached: 450), row(12, "codex", output: 9_999, cached: 0),
      ]
      let end = ten.addingTimeInterval(3 * 3600)
      // The week: 3 500 tokens (350 output) over 6 points.
      let week = limitCapacity(samples, .weekly, hourly: hourly, through: end, minPoints: 5)!
      precondition(week.points == 6 && abs(week.tokens - 3_500 * 100 / 6) < 1e-6)
      precondition(abs(week.output - 350 * 100 / 6) < 1e-6)
      // Below the minimum, or with the last hour not yet read, there is less to go on.
      precondition(limitCapacity(samples, .weekly, hourly: hourly, through: end, minPoints: 7) == nil)
      let unread = end.addingTimeInterval(-60)
      precondition(limitCapacity(samples, .weekly, hourly: hourly, through: unread, minPoints: 5)?.points == 5)
      // The session: 1 000 tokens for 20 points at 10:00 and 500 for 20 at 12:00; 11:00 spans the reset.
      let five = limitCapacity(samples, .fiveHour, hourly: hourly, through: end, minPoints: 20)!
      precondition(five.points == 40 && five.tokens == 3_750 && five.output == 375)
      precondition(limitCapacity([], .weekly, hourly: hourly, through: end, minPoints: 1) == nil)
      // Readings on the hour only, from 9:00. `week` maps an hour to (value, window) at its start.
      func onHour(_ week: [Int: (Double, Int)]) -> [PlanSample] {
        week.map { h, v in
          PlanSample(
            at: ten.addingTimeInterval(Double(h - 10) * 3600 + 20), week: v.0,
            weekReset: weekReset.addingTimeInterval(Double(v.1) * 604_800))
        }
      }
      let rows = (9...12).map { row($0, "claude", output: 0, cached: $0 == 11 ? 10_000 : 1_000) }
      func est(_ s: [PlanSample], _ r: [UsageRow]) -> LimitCapacity? {
        limitCapacity(s, .weekly, hourly: r, through: end, minPoints: 1)
      }
      // A new window that starts higher than the old one ended isn't a rise.
      precondition(est(onHour([10: (5, 0), 11: (30, 1)]), rows) == nil)
      // Hours that end at 100 % don't count, the one reaching it included: only 9:00, 80 -> 90 on 1 000 tokens.
      let capped = onHour([9: (80, 0), 10: (90, 0), 11: (100, 0), 12: (100, 0)])
      precondition(est(capped, rows)?.tokens == 10_000)
      // An hour without a reading near its start or end is skipped, not measured from a far one.
      precondition(est(onHour([9: (10, 0), 11: (30, 0)]), rows) == nil)
      // Points without any Claude Code tokens (all of it on claude.ai) give no estimate rather than 0.
      precondition(est(onHour([10: (10, 0), 11: (30, 0)]), []) == nil)
      let text = capacityText(LimitCapacity(tokens: 108_049_999.6, output: 937_600, points: 1))
      precondition(text == "Celý limit ≈ 108.0 M tokenov (937.6 k output)")
    }
    print("PASS: plan usage parsing, clamping, week elapsed, projection and runs-out time, limit forecasts")

    let stored = Data(
      #"""
      {"claudeAiOauth": {"accessToken": "old", "refreshToken": "r1", "expiresAt": 1793200000000,
        "refreshTokenExpiresAt": 1795000000000, "scopes": ["user:inference", "user:profile"],
        "subscriptionType": "team"},
       "mcpOAuth": {"server": {"accessToken": "keep"}}}
      """#.utf8)
    let token = parseClaudeToken(stored)!
    precondition(token.access == "old" && token.refresh == "r1" && token.scopes == ["user:inference", "user:profile"])
    precondition(token.expiresAt == Date(timeIntervalSince1970: 1_793_200_000))
    precondition(token.expired(at: Date(timeIntervalSince1970: 1_793_199_900)))  // inside the 2-minute margin
    precondition(!token.expired(at: Date(timeIntervalSince1970: 1_793_199_000)))
    precondition(token.canRefresh(at: Date(timeIntervalSince1970: 1_794_000_000)))
    precondition(!token.canRefresh(at: Date(timeIntervalSince1970: 1_795_000_001)))
    // The broken login on this Mac in November 2026: expiresAt 0 is expired, no refresh token means signed out.
    let dead = parseClaudeToken(Data(#"{"claudeAiOauth": {"accessToken": "x", "expiresAt": 0}}"#.utf8))!
    precondition(dead.expired(at: Date()) && !dead.canRefresh(at: Date()))
    precondition(parseClaudeToken(Data(#"{"claudeAiOauth": {"accessToken": ""}}"#.utf8)) == nil)
    precondition(parseClaudeToken(Data(#"{"other": {}}"#.utf8)) == nil)
    // A refresh token without a stored lifetime can still be used.
    let noLifetime = parseClaudeToken(
      Data(#"{"claudeAiOauth": {"accessToken": "a", "refreshToken": "r", "expiresAt": 0}}"#.utf8))!
    precondition(noLifetime.canRefresh(at: Date()) && noLifetime.refreshExpiresAt == nil)
    precondition(
      parseClaudeToken(Data(#"{"claudeAiOauth": {"accessToken": "a", "refreshToken": ""}}"#.utf8))!.refresh == nil)
    // The account in `security find-generic-password` output; a quote-free name only.
    let attributes = """
      keychain: "/Users/x/Library/Keychains/login.keychain-db"
      attributes:
          "acct"<blob>="tadeas"
          "svce"<blob>="Claude Code-credentials"
      """
    precondition(keychainAccount(fromAttributes: attributes) == "tadeas")
    precondition(keychainAccount(fromAttributes: #"    "acct"<blob>=0x74616465  "tade""#) == nil)
    precondition(keychainAccount(fromAttributes: #"    "acct"<blob>="""#) == "")
    precondition(keychainAccount(fromAttributes: "nothing here") == nil)

    let now = Date(timeIntervalSince1970: 1_793_300_000)
    let merged = applyTokenRefresh(
      stored, response: Data(#"{"access_token": "new", "refresh_token": "r2", "expires_in": 28800}"#.utf8), now: now)!
    let fresh = parseClaudeToken(merged)!
    precondition(fresh.access == "new" && fresh.refresh == "r2")
    precondition(fresh.expiresAt == now.addingTimeInterval(28_800) && fresh.refreshExpiresAt == token.refreshExpiresAt)
    let root = try JSONSerialization.jsonObject(with: merged) as! [String: Any]
    let oauth = root["claudeAiOauth"] as! [String: Any]
    precondition(oauth["subscriptionType"] as? String == "team" && oauth["expiresAt"] as? Int64 == 1_793_328_800_000)
    precondition(((root["mcpOAuth"] as? [String: Any])?["server"] as? [String: Any])?["accessToken"] as? String == "keep")
    // No new refresh token keeps the old one; a new lifetime for it is stored.
    let kept = parseClaudeToken(
      applyTokenRefresh(
        stored,
        response: Data(
          #"{"access_token": "n", "refresh_token": "", "expires_in": 60, "refresh_token_expires_in": 100}"#.utf8),
        now: now)!)!
    precondition(kept.refresh == "r1" && kept.refreshExpiresAt == now.addingTimeInterval(100))
    for bad in [#"{"expires_in": 60}"#, #"{"access_token": "n"}"#, #"{"access_token": "n", "expires_in": 0}"#, "x"] {
      precondition(applyTokenRefresh(stored, response: Data(bad.utf8), now: now) == nil, bad)
    }
    print("PASS: Claude Code credentials, refresh merge keeps other keys")
    try sessionTests()
    try updateTests()
  }
  static func noticeAndWrappedTests() throws {
    let money = { (v: Double) in String(format: "€%.2f", v) }
    var costs = ["2026-11-01": 10.0, "2026-11-02": 50, "2026-11-03": 20, "2026-11-04": 5, "2026-11-05": 0, "2026-11-12": 60]
    var log = NoticeLog()
    // Four earlier days of use are too few for a record.
    precondition(recordNotice(costByDay: costs, today: "2026-11-12", log: log, money: money) == nil)
    costs["2026-11-06"] = 1
    let record = recordNotice(costByDay: costs, today: "2026-11-12", log: log, money: money)!
    precondition(record.kind == .record("2026-11-12") && record.body.contains("€60.00") && record.body.contains("€50.00, 2. 11."))
    log = noted(record, in: log)
    precondition(recordNotice(costByDay: costs, today: "2026-11-12", log: log, money: money) == nil)
    costs["2026-11-12"] = 50
    precondition(recordNotice(costByDay: costs, today: "2026-11-13", log: NoticeLog(), money: money) == nil)
    precondition(recordNotice(costByDay: costs, today: "2026-11-12", log: NoticeLog(), money: money) == nil)
    // The week: 2 of 7 days gone with 60 % used runs out before the reset; 90 % warns again; each once.
    let reset = Date(timeIntervalSince1970: 1_800_000_000), now = reset.addingTimeInterval(-5 * 86_400)
    let time = { (d: Date) in String(Int(d.timeIntervalSince1970)) }
    let pace = weekNotice(used: 60, resetsAt: reset, now: now, log: NoticeLog(), time: time)!
    precondition(pace.title == "Claude týždeň dôjde skôr" && pace.body.contains("60 %"))
    var weekLog = noted(pace, in: NoticeLog())
    precondition(weekNotice(used: 70, resetsAt: reset, now: now, log: weekLog, time: time) == nil)
    precondition(weekNotice(used: 40, resetsAt: reset, now: reset.addingTimeInterval(-6.9 * 86_400), log: NoticeLog(), time: time) == nil)
    // Under half the limit nothing warns, even at a pace that would run out (40 % in 2 of 7 days).
    precondition(weekNotice(used: 40, resetsAt: reset, now: now, log: NoticeLog(), time: time) == nil)
    precondition(weekNotice(used: 90, resetsAt: reset, now: now, log: weekLog, time: time)?.title == "Claude týždeň: 90 % minuté")
    precondition(weekNotice(used: 60, resetsAt: reset, now: reset.addingTimeInterval(-60), log: NoticeLog(), time: time) == nil)
    let ninety = weekNotice(used: 91.4, resetsAt: reset, now: now, log: weekLog, time: time)!
    precondition(ninety.title == "Claude týždeň: 91 % minuté" && ninety.body.contains("Zostáva 9 %"))
    weekLog = noted(ninety, in: weekLog)
    precondition(weekNotice(used: 95, resetsAt: reset, now: now, log: weekLog, time: time) == nil)
    precondition(weekNotice(used: 95, resetsAt: reset.addingTimeInterval(7 * 86_400), now: now, log: weekLog, time: time) != nil)
    precondition(weekNotice(used: 95, resetsAt: now.addingTimeInterval(-1), now: now, log: NoticeLog(), time: time) == nil)
    let update = updateNotice(version: "1.15.0", log: NoticeLog())!
    precondition(update.title == "EJAJ 1.15.0 je vonku" && updateNotice(version: "1.15.0", log: noted(update, in: NoticeLog())) == nil)
    print("PASS: record, Claude week and update notifications, each once")
    // Records: dearest days first, a tie goes to more tokens and then the later day, unpriced rows flag the day.
    func row(_ date: String, _ input: Int, model: String = "claude-opus-5") -> UsageRow {
      UsageRow(date: date, provider: "claude", model: model, source: "test", input: input)
    }
    let unit = row("2026-11-01", 1_000_000).cost!
    precondition(unit > 0)
    let dayRows = [
      row("2026-11-01", 1_000_000), row("2026-11-02", 3_000_000), row("2026-11-03", 2_000_000),
      row("2026-11-03", 1_000_000), row("2026-11-04", 500, model: "mystery-model"),
      row("2026-11-05", 1_000_000), row("2026-11-05", 7, model: "mystery-model"),
      row("2026-11-06", 500_000), row("2026-11-06", 9, model: "mystery-model"), row("2026-11-07", 500_000),
    ]
    let top = topPeriods(dayRows)
    precondition(top.map(\.from) == ["2026-11-03", "2026-11-02", "2026-11-05", "2026-11-01", "2026-11-06", "2026-11-07"])
    precondition(top[0].tokens == 3_000_000 && !top[0].unpriced && top[2].unpriced && top[2].tokens == 1_000_007)
    precondition(topPeriods(dayRows, limit: 2).map(\.from) == ["2026-11-03", "2026-11-02"] && topPeriods([]).isEmpty)
    precondition(top.allSatisfy { $0.from == $0.through })
    // Weeks run Monday to Sunday in Bratislava, months from the 1st to the last day, across years too.
    precondition(period(of: "2026-11-23", .week) == ("2026-11-23", "2026-11-29"))
    precondition(period(of: "2026-11-22", .week) == ("2026-11-16", "2026-11-22"))
    precondition(period(of: "2027-01-01", .week) == ("2026-12-28", "2027-01-03"))
    precondition(period(of: "2028-02-14", .month) == ("2028-02-01", "2028-02-29"))
    precondition(period(of: "2026-12-31", .month) == ("2026-12-01", "2026-12-31"))
    // 2–3 Nov fall in the week of 2 Nov, 1 Nov (a Sunday) in the week before; October stays its own month.
    let weekRows = dayRows + [row("2026-10-31", 4_000_000)]
    let weeks = topPeriods(weekRows, .week)
    precondition(weeks.map(\.from) == ["2026-11-02", "2026-10-26"] && weeks[0].through == "2026-11-08")
    precondition(abs(weeks[0].cost - topPeriods(dayRows.filter { $0.date >= "2026-11-02" }, .month)[0].cost) < 1e-9)
    let months = topPeriods(weekRows, .month)
    precondition(months.map(\.from) == ["2026-11-01", "2026-10-01"] && months[1].through == "2026-10-31")
    precondition(months[0].unpriced && !months[1].unpriced && months[0].contains("2026-11-30"))
    precondition(todayRank(dayRows, today: "2026-11-02") == 2 && todayRank(dayRows, today: "2026-11-04") == nil)
    precondition(todayRank(dayRows, today: "2026-11-08") == nil)
    // 2 Nov 2026 is a Monday: the day and its week are different records.
    precondition(recordKey(.day, "2026-11-02") != recordKey(.week, "2026-11-02"))
    // Help opens by itself once per place, and only for places that have a card.
    let firstHelp = helpOnFirstVisit("records", seen: ["overview"])
    precondition(firstHelp.show && firstHelp.seen == ["overview", "records"])
    precondition(!helpOnFirstVisit("records", seen: firstHelp.seen).show && !helpOnFirstVisit("nowhere", seen: []).show)
    precondition(helpTopics.values.allSatisfy { !$0.title.isEmpty && !$0.lines.isEmpty && !$0.lines.contains { $0.contains("—") } })
    print("PASS: records of days, weeks and months: dearest first, ties by tokens, days without a price left out")

    // Wrapped 2026: Opus 5 at $5 input. Rows from 2025 and 2027 stay out.
    func r(_ date: String, _ provider: String, _ model: String, _ input: Int, hour: Int? = nil) -> UsageRow {
      UsageRow(date: date, provider: provider, model: model, source: "t", input: input, requests: 1, hour: hour)
    }
    let rows = [
      r("2025-12-31", "claude", "claude-opus-5", 9_000_000), r("2026-03-01", "claude", "claude-opus-5", 1_000_000),
      r("2026-03-02", "claude", "claude-opus-5", 2_000_000), r("2026-03-03", "gpt", "gpt-5.6-sol", 1_000_000),
      r("2026-03-05", "claude", "claude-opus-5", 1_000_000), r("2027-01-01", "claude", "claude-opus-5", 9_000_000),
    ]
    // 2026-03-02 is a Monday.
    let hourly = [r("2026-03-02", "claude", "claude-opus-5", 2_000_000, hour: 10), r("2026-03-05", "claude", "claude-opus-5", 1_000_000, hour: 22)]
    let t = Date(timeIntervalSince1970: 1_772_000_000)
    let sessions = [
      SessionUsage(provider: "claude", session: "s", project: "shop", start: t, end: t, rows: [rows[1], rows[2]]),
      SessionUsage(provider: "gpt", session: "g", project: "blog", start: t, end: t, rows: [rows[3]]),
      SessionUsage(provider: "claude", session: "old", project: "old", start: t, end: t, rows: [rows[0]]),
    ]
    // A model without a price counts in tokens, not in cost, and is said to be left out. Two requests in one row count
    // as two; cached tokens save at the input price minus the cache-read price (Opus 5: 5 − 0.5).
    var unpriced = r("2026-03-05", "claude", "no-price", 1_000_000); unpriced.requests = 2
    var cached = r("2026-03-05", "claude", "claude-opus-5", 0); cached.cached = 1_000_000
    let mixed = wrapped(year: 2026, rows: rows + [unpriced, cached], hourly: [], sessions: [])
    precondition(mixed.unpricedTokens == 1_000_000 && mixed.tokens == 7_000_000 && mixed.requests == 7)
    precondition(!mixed.models.contains { $0.name == "no-price" } && mixed.cache.saved == 4.5 && mixed.models[0].count == 4)
    let w = wrapped(year: 2026, rows: rows, hourly: hourly, sessions: sessions)
    precondition(w.cost == 24 && w.tokens == 5_000_000 && w.requests == 4 && w.activeDays == 4 && w.firstDay == "2026-03-01")
    precondition(w.topDay == WrappedAmount(name: "2026-03-02", cost: 10))
    precondition(w.models.map(\.name) == ["claude-opus-5", "gpt-5.6-sol"] && w.models[0].count == 3 && w.models[0].cost == 20)
    precondition(w.providers.first == WrappedAmount(name: "claude", cost: 20))
    precondition(w.projects == [WrappedAmount(name: "shop", cost: 15, count: 1), WrappedAmount(name: "blog", cost: 4, count: 1)])
    precondition(w.topSession?.session.session == "s" && w.busiestWeekday == 0 && w.busiestHour == 10)
    precondition(w.streak == 3 && w.streakEnd == "2026-03-03")
    // Count from leaves earlier sessions out, as it does the rows: from 3 March only the Codex session counts.
    let later = wrapped(year: 2026, rows: rows.filter { $0.date >= "2026-03-03" }, hourly: [], sessions: sessions, countFrom: "2026-03-03")
    precondition(later.cost == 9 && later.projects == [WrappedAmount(name: "blog", cost: 4, count: 1)])
    precondition(later.projects.allSatisfy { $0.cost <= later.cost } && later.topSession?.session.session == "g")
    let jan = ISO8601DateFormatter().date(from: "2027-01-03T12:00:00Z")!, dec = ISO8601DateFormatter().date(from: "2026-12-31T22:59:00Z")!
    precondition(wrappedYear(jan) == 2026 && wrappedYear(dec) == 2026 && wrappedYear(ISO8601DateFormatter().date(from: "2027-02-01T12:00:00Z")!) == 2027)
    let empty = wrapped(year: 2024, rows: rows, hourly: hourly, sessions: sessions)
    precondition(empty.cost == 0 && empty.topDay == nil && empty.streak == 0 && empty.busiestHour == nil)
    print("PASS: Wrapped year totals, top day, models, projects, busiest hour and longest streak")
  }
  static func updateTests() throws {
    for (a, b, newer) in [
      ("1.12.0", "1.9.3", true), ("1.12.0", "1.12.0", false), ("1.12", "1.12.0", false), ("1.12.1", "1.12", true),
      ("2.0.0", "1.99.9", true), ("1.12.0", "1.12", false), ("1.8.1", "1.12.0", false), ("1.12.0-beta", "1.0", false), ("v1.2", "1.0", false),
    ] { precondition(isNewer(a, than: b) == newer, "\(a) vs \(b)") }
    precondition(versionParts("1..2") == nil && versionParts("") == nil && versionParts("1.2.3.4.5") == nil)
    let digest = String(repeating: "ab", count: 32)
    func release(_ extra: [String: Any] = [:], asset: [String: Any]? = nil) -> Data {
      var r: [String: Any] = [
        "tag_name": "v1.13.0", "draft": false, "prerelease": false, "body": "**New** tab",
        "html_url": "https://github.com/tadeaskaminsky/ejaj/releases/tag/v1.13.0",
        "assets": [
          ["name": "notes.txt", "browser_download_url": "https://example.com/notes.txt"],
          asset ?? [
            "name": "EJAJ-macOS.zip", "digest": "sha256:" + digest.uppercased(),
            "browser_download_url": "https://github.com/tadeaskaminsky/ejaj/releases/download/v1.13.0/EJAJ-macOS.zip",
          ],
        ],
      ]
      for (k, v) in extra { r[k] = v }
      return try! JSONSerialization.data(withJSONObject: r)
    }
    let r = parseLatestRelease(release())!
    precondition(r.version == "1.13.0" && r.sha256 == digest && r.notes == "**New** tab")
    precondition(r.zip.lastPathComponent == "EJAJ-macOS.zip" && r.page?.host == "github.com")
    precondition(parseLatestRelease(release(["draft": true])) == nil)
    precondition(parseLatestRelease(release(["prerelease": true])) == nil)
    precondition(parseLatestRelease(release(["tag_name": "nightly"])) == nil)
    precondition(parseLatestRelease(release(asset: ["name": "Other.zip", "browser_download_url": "https://x.y/z"])) == nil)
    // Plain http only from this Mac; a malformed digest refuses the release; no digest is allowed (older releases).
    let httpAsset: [String: Any] = ["name": "EJAJ-macOS.zip", "browser_download_url": "http://example.com/EJAJ-macOS.zip"]
    precondition(parseLatestRelease(release(asset: httpAsset)) == nil)
    let local: [String: Any] = ["name": "EJAJ-macOS.zip", "browser_download_url": "http://127.0.0.1:8765/EJAJ-macOS.zip"]
    let localRelease = parseLatestRelease(release(asset: local))
    precondition(localRelease != nil && localRelease?.sha256 == nil)
    precondition(isLocalTestURL(URL(string: "http://localhost:8765/x")!) && !isLocalTestURL(URL(string: "http://localhost@evil.com/x")!))
    for bad in ["sha256:" + String(repeating: "a", count: 63), "sha256:" + String(repeating: "g", count: 64)] {
      var asset = local; asset["digest"] = bad
      precondition(parseLatestRelease(release(asset: asset)) == nil, bad)
    }
    let badDigest: [String: Any] = [
      "name": "EJAJ-macOS.zip", "digest": "sha256:xyz", "browser_download_url": "https://x.y/EJAJ-macOS.zip",
    ]
    precondition(parseLatestRelease(release(asset: badDigest)) == nil && parseLatestRelease(Data("[]".utf8)) == nil)
    precondition(sha256Hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    // The swap: waits for the old process, replaces the bundle, removes the leftovers and opens the new one.
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let app = root.appendingPathComponent("Apps/EJAJ.app"), work = root.appendingPathComponent("work")
    let new = work.appendingPathComponent("unpacked/EJAJ.app"), old = root.appendingPathComponent("Apps/.EJAJ.app.old")
    let opened = root.appendingPathComponent("opened"), note = root.appendingPathComponent("update-failed.txt")
    for (dir, text) in [(app, "1.12.0"), (new, "1.13.0")] {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try text.write(to: dir.appendingPathComponent("version"), atomically: true, encoding: .utf8)
    }
    // The old process is still running for a second; the swap has to wait for it.
    let running = Process(); running.executableURL = URL(fileURLWithPath: "/bin/sleep"); running.arguments = ["1"]
    try running.run()
    func swap(_ opener: String) {
      let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh")
      p.arguments = [
        "-c", swapScript, "t", String(running.processIdentifier), app.path, new.path, old.path, work.path, note.path,
        "1.13.0", opener,
      ]
      p.standardError = FileHandle.nullDevice
      try! p.run(); p.waitUntilExit()
    }
    let started = Date()
    swap("touch \(opened.path)")
    precondition(Date().timeIntervalSince(started) > 0.7, "the swap didn't wait for the old process")
    running.waitUntilExit()
    precondition((try? String(contentsOf: app.appendingPathComponent("version"), encoding: .utf8)) == "1.13.0")
    precondition(!FileManager.default.fileExists(atPath: old.path) && !FileManager.default.fileExists(atPath: work.path))
    precondition(FileManager.default.fileExists(atPath: opened.path) && Updater.takeFailureNote(note) == nil)
    // A copy that fails puts the old bundle back and leaves a note for the next launch, read once.
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    swap(":")
    precondition((try? String(contentsOf: app.appendingPathComponent("version"), encoding: .utf8)) == "1.13.0")
    precondition(!FileManager.default.fileExists(atPath: work.path))
    precondition(Updater.takeFailureNote(note)?.hasPrefix("EJAJ 1.13.0 couldn't be installed") == true)
    precondition(Updater.takeFailureNote(note) == nil)
    print("PASS: release parsing, version order, checksums, swapping the bundle and putting it back on failure")
  }
  static func sessionTests() throws {
    let home = "/Users/me", repos: Set<String> = ["/Users/me/work/shop", "/Users/me/work/shop/.claude/worktrees/x"]
    func project(_ cwd: String?) -> ProjectRef { projectOf(cwd: cwd, home: home) { repos.contains($0) } }
    precondition(project("/Users/me/work/shop") == ProjectRef(name: "shop", folder: "~/work/shop"))
    precondition(project("/Users/me/work/shop/packages/api/") == ProjectRef(name: "shop", folder: "~/work/shop"))
    // A worktree is its repository, even though the worktree has its own .git.
    precondition(project("/Users/me/work/shop/.claude/worktrees/x/src") == ProjectRef(name: "shop", folder: "~/work/shop"))
    precondition(project("/Users/me/notes/drafts") == ProjectRef(name: "drafts", folder: "~/notes/drafts"))
    precondition(project("/Users/me") == ProjectRef(name: "Home folder", folder: "~"))
    precondition(project("/opt/tool") == ProjectRef(name: "tool", folder: "/opt/tool"))
    precondition(
      project("/Users/me/Library/Application Support/Claude/scratch-workspaces/a/b/scratch-1").name == "Scratch")
    precondition(project("/Users/me/Documents/Codex/2026-10-16/spr") == ProjectRef(name: "Scratch", folder: nil))
    precondition(project("/private/tmp/claude-501/x") == ProjectRef(name: "Temporary", folder: nil))
    precondition(project("/var/folders/ab/T/x").name == "Temporary" && project("/tmp").name == "Temporary")
    precondition(project(nil).name == "Unknown folder" && project("relative").name == "Unknown folder")
    for (seconds, text) in [(20.0, "<1 min"), (45 * 60, "45 min"), (3600, "1 h"), (2 * 3600 + 13 * 60, "2 h 13 min"),
      (76 * 3600, "3 d 4 h"), (48 * 3600, "2 d"), (-5, "<1 min")] as [(Double, String)]
    {
      precondition(durationText(seconds) == text, "\(seconds) → \(durationText(seconds))")
    }
    // Ranges, platforms and grouping by name, most expensive first.
    func row(_ date: String, _ provider: String, _ input: Int) -> UsageRow {
      UsageRow(
        date: date, provider: provider, model: provider == "gpt" ? "gpt-5.6-sol" : "claude-opus-5", source: "t",
        input: input, requests: 1)
    }
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    let list = [
      SessionUsage(
        provider: "claude", session: "a", project: "shop", folder: "~/work/shop", start: t0, end: t0,
        rows: [row("2026-11-01", "claude", 1_000_000), row("2026-11-10", "claude", 2_000_000)]),
      SessionUsage(
        provider: "gpt", session: "b", project: "shop", folder: "~/old/shop", start: t0, end: t0.addingTimeInterval(60),
        rows: [row("2026-11-10", "gpt", 1_000_000)]),
      SessionUsage(
        provider: "claude", session: "c", project: "blog", folder: "~/blog", start: t0, end: t0,
        rows: [row("2026-10-01", "claude", 10_000_000)]),
    ]
    let all = totalsByProject(totalsBySession(list, from: nil, through: "2026-11-12", provider: "all"))
    precondition(all.map(\.name) == ["blog", "shop"] && all[0].cost == 50 && all[1].cost == 19)
    precondition(all[1].folders == ["~/old/shop", "~/work/shop"] && all[1].sessions.map(\.session.session) == ["a", "b"])
    precondition(all[1].last == t0.addingTimeInterval(60) && all[1].tokens == 4_000_000)
    let recent = totalsBySession(list, from: "2026-11-05", through: "2026-11-12", provider: "all")
    precondition(recent.map(\.session.session) == ["a", "b"] && recent[0].cost == 10 && recent[0].requests == 1)
    let codex = totalsBySession(list, from: nil, through: "2026-11-12", provider: "gpt")
    precondition(codex.count == 1 && codex[0].cost == 4)
    precondition(totalsBySession(list, from: nil, through: "2026-10-31", provider: "all").map(\.session.session) == ["c"])
    // Both ends of the range count: today's rows are on `through`, Count from's day is on `from`.
    let edges = totalsBySession(list, from: "2026-11-01", through: "2026-11-01", provider: "all")
    precondition(edges.map(\.session.session) == ["a"] && edges[0].cost == 5)
    // A model without a price leaves the cost out and marks the session and its project.
    var unknown = row("2026-11-10", "gpt", 1_000_000); unknown.model = "gpt-unpriced"
    var mixed = list[1]; mixed.rows.append(unknown)
    let marked = totalsByProject(totalsBySession([list[0], mixed], from: nil, through: "2026-11-12", provider: "all"))
    precondition(marked[0].cost == 19 && marked[0].unpriced && marked[0].sessions.filter(\.unpriced).count == 1)
    precondition(!all.contains(where: \.unpriced))
    print("PASS: projects from working folders, worktrees, scratch; session totals by range, platform and project")
    // Opus 5: input 5, read 0.5, write 6.25, write 1h 10. A million of each: reads save 4.5, writes add 1.25 + 5.
    let cachedRow = UsageRow(
      date: "2026-11-10", provider: "claude", model: "claude-opus-5", source: "t", input: 1_000_000, cached: 1_000_000,
      write: 1_000_000, write1h: 1_000_000)
    precondition(cachedRow.cacheEffect == CacheEffect(saved: 4.5, premium: 6.25))
    var fastRow = cachedRow; fastRow.tier = "fast"
    precondition(fastRow.cacheEffect == CacheEffect(saved: 9, premium: 12.5) && cacheEffect([cachedRow, fastRow]).net == -5.25)
    // The 5-minute and the 1-hour writes have their own rates: 1M at 6.25 and 2M at 10, less input, add 1.25 + 10.
    var mixedWrites = cachedRow; mixedWrites.write1h = 2_000_000
    precondition(mixedWrites.cacheEffect == CacheEffect(saved: 4.5, premium: 11.25))
    var unpricedRow = cachedRow; unpricedRow.model = "nope"
    precondition(unpricedRow.cacheEffect == nil && cacheEffect([unpricedRow, cachedRow]).saved == 4.5)
    // 2026-11-09 is a Monday, 2026-11-15 a Sunday.
    func hourRow(_ date: String, _ hour: Int?, _ input: Int) -> UsageRow {
      UsageRow(date: date, provider: "claude", model: "claude-opus-5", source: "t", input: input, requests: 1, hour: hour)
    }
    let grid = weekHourGrid([
      hourRow("2026-11-09", 9, 1_000_000), hourRow("2026-11-16", 9, 1_000_000), hourRow("2026-11-15", 23, 2_000_000),
      hourRow("2026-11-09", 14, 1_000_000),
      hourRow("2026-11-15", nil, 5), hourRow("bad", 3, 5),
    ])
    // Two hours on the same Monday are one day.
    precondition(grid.cells[0][9] == WeekHour(cost: 10, tokens: 2_000_000, requests: 2) && grid.days[0] == 2)
    precondition(grid.cells[6][23].cost == 10 && grid.days[6] == 1 && grid.cells[3].allSatisfy { $0 == WeekHour() })
    let now = t0.addingTimeInterval(3600)
    // Ten minutes is the edge; newest first; a clock ahead by more than a minute doesn't count as running.
    var live = list[0]; live.end = now.addingTimeInterval(-120)
    var edge = list[1]; edge.end = now.addingTimeInterval(-600)
    var stale = list[2]; stale.end = now.addingTimeInterval(-601)
    var ahead = list[0]; ahead.session = "d"; ahead.end = now.addingTimeInterval(120)
    let running = runningSessions(
      totalsBySession([edge, stale, live, ahead], from: nil, through: "2026-11-12", provider: "all"), now: now)
    precondition(running.map(\.session.session) == ["a", "b"])
    print("PASS: cache savings and write premium, week-hour grid, running sessions")
    // 23:30 UTC on 30 November is already 1 December in Bratislava; 6 January is the last day.
    let iso = ISO8601DateFormatter()
    for (t, on) in [
      ("2026-11-30T22:59:00Z", false), ("2026-11-30T23:30:00Z", true), ("2026-12-24T12:00:00Z", true),
      ("2027-01-06T22:00:00Z", true), ("2027-01-06T23:30:00Z", false), ("2026-07-01T12:00:00Z", false),
    ] { precondition(christmasSeason(iso.date(from: t)!) == on, t) }
    // A garland of 30 bulbs in 5 colours: at every step each colour keeps a lit bulb, and the dimmed ones move.
    var dimmedSets = Set<[Int]>()
    for step in 0..<200 {
      let lit = (0..<30).map { bulbLit($0, step: step) }
      for colour in 0..<5 { precondition((0..<30).contains { $0 % 5 == colour && lit[$0] }, "colour \(colour) dark at \(step)") }
      let share = Double(lit.filter { $0 }.count) / 30
      precondition(share > 0.5 && share < 1 || share == 1, "\(share) lit at \(step)")
      dimmedSets.insert((0..<30).filter { !lit[$0] })
    }
    precondition(dimmedSets.count > 150)
    print("PASS: Christmas season from 1 December to 6 January, Bratislava time; garland twinkle never darkens a colour")
    try noticeAndWrappedTests()

    // The collector: a Claude session with a subagent file, titles, and a Codex thread with a subagent under it.
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = root.appendingPathComponent("code/shop"), sub = repo.appendingPathComponent("api")
    try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
    let claude = root.appendingPathComponent(".claude/projects/shop"), codexDir = root.appendingPathComponent(".codex")
    try FileManager.default.createDirectory(
      at: claude.appendingPathComponent("s1/subagents"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      at: codexDir.appendingPathComponent("sessions"), withIntermediateDirectories: true)
    func json(_ o: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)! }
    func message(_ id: String, _ ts: String, cwd: String, session: String = "s1") -> String {
      json([
        "timestamp": ts, "requestId": "r" + id, "sessionId": session, "cwd": cwd,
        "message": ["id": id, "model": "claude-opus-5", "usage": ["input_tokens": 1_000_000, "output_tokens": 0]],
      ])
    }
    try [
      json(["type": "ai-title", "aiTitle": "Generated", "sessionId": "s1"]),
      message("m1", "2026-11-10T09:00:00Z", cwd: sub.path),
      json(["type": "custom-title", "customTitle": "Fix checkout", "sessionId": "s1"]),
      json(["type": "ai-title", "aiTitle": "Generated later", "sessionId": "s1"]),
    ].joined(separator: "\n").write(to: claude.appendingPathComponent("s1.jsonl"), atomically: true, encoding: .utf8)
    try message("m2", "2026-11-10T11:30:00Z", cwd: repo.path).write(
      to: claude.appendingPathComponent("s1/subagents/agent-1.jsonl"), atomically: true, encoding: .utf8)
    // A session that moved from notes to the repo belongs to the repo, whatever order the file lists the requests in.
    try [
      message("m4", "2026-11-10T15:00:00Z", cwd: repo.path, session: "s2"),
      message("m3", "2026-11-10T14:00:00Z", cwd: root.appendingPathComponent("notes").path, session: "s2"),
    ].joined(separator: "\n").write(to: claude.appendingPathComponent("s2.jsonl"), atomically: true, encoding: .utf8)
    func rollout(_ id: String, session: String, parent: String?) -> String {
      var meta: [String: Any] = ["id": id, "session_id": session, "cwd": root.appendingPathComponent("notes").path]
      if let parent { meta["parent_thread_id"] = parent }
      return [
        json(["type": "session_meta", "timestamp": "2026-11-11T08:00:00Z", "payload": meta]),
        json(["type": "turn_context", "payload": ["model": "gpt-5.6-sol"]]),
        json([
          "timestamp": "2026-11-11T08:05:00Z", "type": "event_msg",
          "payload": [
            "type": "token_count",
            "info": ["total_token_usage": ["input_tokens": 1_000_000], "last_token_usage": ["input_tokens": 1_000_000]],
          ],
        ]),
      ].joined(separator: "\n")
    }
    try rollout("t1", session: "t1", parent: nil).write(
      to: codexDir.appendingPathComponent("sessions/a.jsonl"), atomically: true, encoding: .utf8)
    try rollout("t2", session: "t1", parent: "t1").write(
      to: codexDir.appendingPathComponent("sessions/b.jsonl"), atomically: true, encoding: .utf8)
    try [json(["id": "t1", "thread_name": "Old name"]), "broken", json(["id": "t1", "thread_name": "Notes cleanup"])]
      .joined(separator: "\n").write(to: codexDir.appendingPathComponent("session_index.jsonl"), atomically: true, encoding: .utf8)
    let collector = Collector(environment: [:])
    let data = collector.collect(home: root)
    let sessions = data.sessions ?? []
    precondition(sessions.count == 3 && data.skipped == 0, "\(sessions.map(\.id)) skipped \(data.skipped)")
    let s1 = sessions.first { $0.id == "claude|s1" }!
    precondition(s1.title == "Fix checkout" && s1.project == "shop" && s1.folder == "~/code/shop")
    precondition(s1.rows.reduce(0) { $0 + $1.requests } == 2 && s1.end.timeIntervalSince(s1.start) == 9000)
    precondition(sessions.first { $0.id == "claude|s2" }?.project == "shop")
    let t1 = sessions.first { $0.id == "gpt|t1" }!
    precondition(t1.title == "Notes cleanup" && t1.project == "notes" && t1.rows.reduce(0) { $0 + $1.requests } == 2)
    // Session rows add up to the daily rows.
    precondition(sessions.flatMap(\.rows).reduce(0) { $0 + $1.tokens } == data.rows.reduce(0) { $0 + $1.tokens })
    // A rename in the index alone is picked up on the next refresh.
    try json(["id": "t1", "thread_name": "Renamed"]).write(
      to: codexDir.appendingPathComponent("session_index.jsonl"), atomically: true, encoding: .utf8)
    let renamed = collector.collect(home: root).sessions ?? []
    precondition(renamed.first { $0.id == "gpt|t1" }?.title == "Renamed")
    // The Claude log didn't change, so its titles come from the collector's cache and must still be there.
    precondition(renamed.first { $0.id == "claude|s1" }?.title == "Fix checkout" && collector.scans == 2)
    // Saved and read back. Snapshots without sessions load too (see the legacy snapshot above).
    let back = try JSONDecoder().decode(Dataset.self, from: try JSONEncoder().encode(data))
    precondition(back.sessions?.count == 3 && back.sessions?.first { $0.id == "claude|s1" }?.title == "Fix checkout")
    print("PASS: sessions with subagents, titles, Codex thread names and renames, project folders")

    // The log timestamps are read without ISO8601DateFormatter, which cost most of a refresh. Same instant as it.
    let isoFraction = ISO8601DateFormatter(), isoPlain = ISO8601DateFormatter()
    isoFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    for text in [
      "2026-12-02T06:33:50.123Z", "2026-12-02T06:33:50Z", "2024-02-29T23:59:59.999Z", "2026-03-29T00:30:00.000Z",
      "2026-10-25T00:59:59.5Z", "1999-12-31T23:00:00Z", "2026-01-01T00:00:00.123456Z", "2100-03-01T12:00:00Z",
      "2026-12-02T22:59:59.9999999Z",
    ] {
      let fast = utcTimestamp(text)!, slow = (isoFraction.date(from: text) ?? isoPlain.date(from: text))!
      precondition(abs(fast.timeIntervalSince(slow)) < 0.001, "\(text): \(fast) vs \(slow)")
    }
    // Anything else goes to the formatter: offsets, impossible dates, a space for T, an empty fraction.
    for text in [
      "2026-12-02T06:33:50+01:00", "2026-02-30T00:00:00Z", "2023-02-29T00:00:00Z", "2026-13-01T00:00:00Z",
      "2026-12-02 06:33:50Z", "2026-12-02T24:00:00Z", "2026-12-02T06:33:50.Z", "2026-12-02T06:33:50.12aZ", "",
      "2026-12-02", "0000-01-01T00:00:00Z", "2026-12-02T06:33:50.123",
    ] { precondition(utcTimestamp(text) == nil, text) }
    let stampCollector = Collector(environment: [:])
    precondition(stampCollector.timestamp("2026-12-02T07:33:50+01:00") == isoPlain.date(from: "2026-12-02T06:33:50Z"))
    precondition(stampCollector.timestamp("yesterday") == nil)
    // Day and hour in Bratislava, stored per UTC hour, across both clock changes and New Year.
    for (first, last) in [
      ("2026-03-28T20:00:00Z", "2026-03-29T06:00:00Z"), ("2026-10-24T20:00:00Z", "2026-10-25T06:00:00Z"),
      ("2025-12-31T21:00:00Z", "2026-01-01T03:00:00Z"),
    ] {
      var moment = isoPlain.date(from: first)!
      while moment < isoPlain.date(from: last)! {
        let local = stampCollector.localHour(moment)
        precondition(
          local.day == dayFormatter.string(from: moment) && local.hour == bratislava.component(.hour, from: moment))
        moment += 17 * 60
      }
    }
    // Through collect(): a record at 23:30:00.123Z is past midnight in Bratislava, on the next day at hour 0.
    let night = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: night) }
    let nightLogs = night.appendingPathComponent(".claude/projects/p")
    try FileManager.default.createDirectory(at: nightLogs, withIntermediateDirectories: true)
    let late: [String: Any] = [
      "timestamp": "2026-11-05T23:30:00.123Z", "requestId": "late",
      "message": ["id": "late", "model": "claude-opus-5", "usage": ["input_tokens": 7, "output_tokens": 3]],
    ]
    try String(data: try JSONSerialization.data(withJSONObject: late), encoding: .utf8)!
      .write(to: nightLogs.appendingPathComponent("late.jsonl"), atomically: true, encoding: .utf8)
    let nightData = Collector(environment: [:]).collect(home: night)
    precondition(nightData.rows.map(\.date) == ["2026-11-06"] && nightData.skipped == 0)
    precondition(nightData.hourly?.map(\.hour) == [0] && nightData.hourly?.first?.date == "2026-11-06")
    print("PASS: log timestamps without the formatter, Bratislava day and hour per UTC hour")
  }
}
