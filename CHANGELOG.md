# Changelog

## 1.27.1 (2026-12-22)

- Claude Opus 5.6 and Sonnet 5.6 have prices, so their requests count in the API cost. Before, they showed tokens but no cost. Both cost the same as the 5.5 models: Opus $4 per million input tokens, $20 output and $0.20 for cache reads, Sonnet $2, $10 and $0.10. Fast mode doubles the Opus 5.6 rates.
- Checked: prices against Anthropic's pricing page on 22 December, build and all tests, including fast mode, US-only and both names. The running dashboard's figures have not been compared by hand.

## 1.27.0 (2026-12-18)

- The Limits tab has a Claude / Codex switch. It shows one platform's weekly limit at a time and opens on Claude. Codex weeks have the same columns and cards as Claude's: Codex tokens and API cost, how far the limit got and what a whole limit cost at that rate.
- EJAJ reads the Codex limit from Codex's own logs, which record it with every answer, so Codex weeks have a percentage as far back as the logs go. Codex starts a window at the first use and OpenAI sometimes resets one early, so a Codex row follows the resets in the logs and can be shorter than 7 days.
- Only the plan's limit counts. GPT-5.3 Codex Spark has a limit of its own, and its sessions are left out.
- Checked: build and all tests, including the Codex windows, early resets, gaps and the Spark filter, and a render of the tab from this Mac's real logs. Not checked: clicking the switch in the running app.

## 1.26.1 (2026-12-17)

- EJAJ now counts GPT-6.3 Astra costs, including Fast mode and long prompts. Its API rates match GPT-6.2 Astra, whose existing rates were checked again against OpenAI's pricing page.
- Checked: build and all tests, including prices for both Astra versions. The running dashboard's figures have not been compared by hand.

## 1.26.0 (2026-12-09)

- When EJAJ can't read your Claude limits, an orange chip appears in the dashboard's top bar, next to the tab picker. With no usable Claude Code login it says "Sign in to Claude", and its Sign in button opens Terminal on `claude auth login`. EJAJ reads the limits again when you switch back to it. Any other failed read says "Limits unavailable" and shows the error, with a Try again button. A failed read that still has the last numbers behind it stays quiet.
- Web searches now count in costs, charts, records and the Models table even for a model whose token prices are unknown. The Models table shows such a cost with a `*`.
- A refresh that couldn't read some log files no longer replaces the saved history or rewrites its file.
- Checked: build and all tests, including the chip's rules and the login script. Not checked: the chip on screen and the Terminal sign-in, since clicks in the running app can't be exercised from a session.

## 1.25.0 (2026-12-03)

- The Limits tab shows only what EJAJ actually read again. The `~` estimates for older weeks from 1.24.0 are gone: weeks from before EJAJ kept the readings say "not read", and the A whole limit card is back to the median of the finished weeks read at 5 % or more.
- Weeks without any Claude Code use show "–" in place of "not read".
- Checked: build and all tests, and the tab rendered from this Mac's history and its real readings.

## 1.24.0 (2026-12-03)

- Weeks of the Limits tab from before EJAJ kept the weekly readings no longer just say "not read". They show a faint estimate with a `~`: the week's API cost at what a whole limit costs. Neither the plan's endpoint nor Claude Code keeps older readings, so this is the closest there is. Hover it for the rate and how many weeks it rests on. A week whose models have no price gets no estimate, and one only partly priced has a `*`.
- The A whole limit card and the estimates use one figure: the median over the weeks read at 20 % or more, the running one included. Weeks that hit 100 % count only when there are no others, because the figure stops there while extra usage goes on costing. Before, the card took every finished week read at 5 % or more.
- Weeks without any Claude Code use show "–" in place of a percentage.
- Checked: build and all tests (new ones cover the rate, its median, the 20 % and 100 % rules and weeks without a price), and the tab rendered from this Mac's history and its real readings. Not checked: hovering the estimates in the running app.

## 1.23.0 (2026-12-03)

- New **Limits** tab: one row per Claude weekly limit, from one reset to the next, newest first. Each row shows the Claude Code tokens and API cost of that week, how far the limit got, and what a whole limit (100 %) cost at that week's rate. Cards on top give the average finished week, the average peak and the median cost of a whole limit. It counts Claude Code only, over all time from Count from, so the tab has no Platform or Range picker.
- EJAJ now keeps the highest weekly reading of every week for good, starting with the 7 days of readings it already had. Older weeks say "not read" where the percentage would be. If the stored peaks ever fail to load, they are set aside instead of being overwritten.
- When Anthropic moves the reset to another day, the earlier weeks keep the boundaries they really had, taken from the stored resets. An early reset that cuts a week short leaves plain 7-day steps.
- Checked: build and all tests (new ones cover the windows, a moved reset, an early reset, the peaks and the cards), and the tab rendered from this Mac's history with live plan numbers. Not checked: clicking through the tab in the running app.

## 1.22.3 (2026-12-02)

- The calendar follows the Tokens/Cost switch. With Tokens picked, each day shows its tokens (182.7 M) instead of its cost, and the shading, the flame of the month's biggest day and the Claude/Codex bar go by tokens too. Before, the switch changed only the chosen day's hourly chart, so the days showed money under Tokens. The day and week banners still compare cost.
- With Tokens picked, the chosen day's cost above the banners gets a `*` when it leaves out models without a price, and the note under the grid explains it. In Cost, the days keep their `*` as before.
- `scripts/render-calendar.sh` takes `cost` to render the days in money, and stops on an argument it doesn't know instead of ignoring it.
- Checked: build and all tests, and the calendar rendered from this Mac's history with Tokens and with Cost. Not checked: flipping the switch in the running app, which a render can't do.

## 1.22.2 (2026-12-02)

- Uses far less energy. While Claude Code or Codex was running, every 30-second read kept a whole CPU core busy for about 5 seconds, and macOS listed EJAJ under Using Significant Energy. Two thirds of that went into reading the timestamp of every record with ISO8601DateFormatter. EJAJ now reads the timestamp form both tools write itself, and works out the Bratislava day and hour once per hour instead of once per record. With this Mac's history (about 4.5 GB of logs) a read takes about 0.75 s instead of 5.1 s, and the totals for every past day come out the same.
- The Refresh icon turns only for a read you asked for, from the button, the menu or a session folder change, no longer for the reads every 30 seconds. Its turning redrew the whole dashboard for as long as the read took. A click during a read now reads once more when that read ends, so new tokens show up right away. Before, the button was greyed out until the read ended.
- history.json is rewritten only when the logs or the session folders changed, not on every read.
- Checked: build and all tests. A new test compares the timestamp reader with ISO8601DateFormatter, and the hourly day and hour with the old calculation across both clock changes and New Year, and checks that a record at 23:30 UTC in November counts on the next day. A timing harness ran the old and the new collector on this Mac's real logs: 7 reads at 5.0–5.3 s against 11 at 0.64–1.42 s, with identical daily and hourly rows before today. Reviewers fuzzed the reader against the formatter on 700,000 random strings without a difference above 1 ms. Not checked: the energy figure in macOS and the icon on screen, which only the installed app shows.

## 1.22.1 (2026-11-30)

- Smoother glass. Switching to Sessions no longer stalls: the All sessions table builds only the rows on screen instead of every session at once. Its first frame now takes about 3.5 ms instead of 25 ms, measured with this Mac's 474 sessions.
- Cards are a see-through surface over the window's frost with a light top edge, no longer Liquid Glass. Glass on every card was redrawn on each frame and didn't keep up with a 120 Hz display. The pickers and toolbar buttons stay Liquid Glass.
- A new tab still rises into place, but the old tab goes at once instead of fading out. Both tabs used to be drawn for the whole animation.
- Checked: build and all tests. A timing harness compared the dashboard's first frame on the Overview and Sessions tabs before and after. Screenshots of the real window, which showed that the gear button went blank inside a glass container, so that row is left out of it. Not checked: the frame rate on screen and how the switch feels, which only the running app shows.

## 1.22.0 (2026-11-29)

- Glass. On macOS 26 and later the dashboard and the quick view sit on frosted glass: what is behind the window shows through blurred, under a veil of the app's own dark or light colour. Cards, the pickers and the toolbar buttons are Liquid Glass, and the pickers and buttons light up under the pointer. Earlier macOS versions look as before.
- Motion. A tab's content rises into place, the selected pill in a picker springs to its new spot, the big figures roll to their new value when the range changes or new tokens come in (the quick view's amount too), help cards unfold, and the quick view fades in. With Reduce Motion on, all of it is a short fade.
- Fixed: on a quiet day without the Claude limits the quick view cut off the bottom of its help card, which was 11 pt taller than the figures. The panel now takes the taller of the two.
- Checked: the window tests now build the dashboard window the app opens, glass included. At its smallest size the dashboard keeps 880 x 560 below the title bar, a zoom fills the whole screen, and the quick view fits both its figures and its help and leaves the help open or closed as it was. Removing each guard in turn (the constraints holding the dashboard in the frost, the restore after measuring, a width cap and a height cap) makes a test fail. Screenshots of the dashboard with the frost backdrop in the running app. A review found the quick view's veil painted twice, which left a lighter band under the figures. It also found that the window test didn't build the glass window, so the frost had cut the dashboard's minimum height by 32 pt, and that the test missed a lost help restore. All three are fixed. Not checked: the quick view and the motion on screen. EJAJ couldn't click its own menu-bar icon, and screenshots don't show movement. The look on macOS 13 to 25, since this Mac runs 27.

## 1.21.0 (2026-11-27)

- How many tokens a whole Claude limit holds. Under each limit in the quick view, "Celý limit ≈ 108.0 M tokenov (937.6 k output)" estimates how many Claude Code tokens a full session and a full week take at your recent mix of models. It compares each whole hour's tokens with how far the limit rose in that hour, over the last 7 days, and appears once there are at least 20 points of the session or 5 of the week to go on. Hours that cross a reset, lack a reading near their start or end, or end at 100 % are left out. Use on claude.ai raises the limit without Claude Code tokens, so the estimate errs low. Hovering the calendar's Claude week banner gives the weekly figure in English.
- EJAJ now keeps 7 days of limit readings instead of 24 hours. The forecasts still go by the last 45 minutes and 24 hours.
- Checked: tests for the estimate (rises and points per hour, the Claude-only filter, hours not yet read, the reset, a new window starting higher, hours at 100 %, gaps in readings, no tokens, the minimum points and the Slovak line). Each guard was removed in turn to confirm a test fails without it. Also tested: 7-day retention, and that a 30-hour-old reading doesn't set the 24-hour pace. A render of the quick view with test readings. A review found that hours at the capped 100 % pushed the estimate up and that the reset check had no test of its own; both are fixed. Not checked: the estimate with real readings, since EJAJ had only a few hours of them and no whole hour yet. window-tests' quick-view help height check failed in some runs, on 1.20.0 as well, and passed in the packaging run.

## 1.20.0 (2026-11-23)

- When the Claude limits run out. The quick view has a **LIMITY CLAUDE** block with the 5-hour session limit and the weekly limit: what each is at, and either "Dôjde ~15:58, o 1 h 3 min" or "Vydrží do resetu 16:24, skončíš na ~78 %". EJAJ keeps 24 hours of the limit readings it takes every 5 minutes. The session goes by the pace of the last 45 minutes, the week by the faster of the week so far and the last 24 hours.
- A notification when the session limit would run out within 30 minutes, once per 5-hour window. The weekly "dôjde skôr" warning now uses the same forecast as the banner.
- The calendar's Claude week banner uses the forecast too and says "(24 h pace)" when the last 24 hours set it. The 5-hour figure gets "out ~16:01". The banner no longer repeats the used share next to "% left", so it fits at the narrowest window.
- Checked: tests for the readings (replacing, dropping after 24 hours), both paces, readings of an earlier window ignored, the minimum spans, run-out times, the Slovak lines and the session warning, including that 20 session warnings don't push the week's warning out of the log so it isn't sent twice. Renders of the quick view and the banner with sample numbers. A review found that shared log, the week warning disagreeing with the banner, and the run-out time drifting between reads. All three are fixed. Not checked: the forecast against a real session running out, and clicks in the running app.

## 1.19.0 (2026-11-23)

- Help in the app. Every dashboard tab has a short card on what it shows, and the quick view has one in Slovak. Each card opens by itself the first time you open its tab or the quick view, once, and after that from the **?** button in the toolbar or next to "DNES SI PREJEBAL". The x or Esc closes it. In the quick view the card takes the place of the figures.
- Fixed: since 1.18.0 the quick view cut off its Dashboard button. The rank line and a three-line verdict made it taller than the fixed 362 pt panel. The panel now takes the height its content needs.
- Checked: tests for showing help once per place, a card for every tab and for the quick view, and the quick view's help being no taller than its figures. Measured on this Mac's data, the quick view is 397 pt tall, 358 pt with help and 415 pt with the Christmas lights. Renders of the cards. A review checked that the help text matches each tab. It caught the cut-off quick view, an Overview line claiming Range applies to every tab, and the quick view's help being marked as seen at launch before it was ever shown. All three are fixed. Not checked: clicks in the running app, and whether Esc in the Rename popover closes the help card instead of the popover.

## 1.18.0 (2026-11-23)

- **Records** ranks weeks and months as well as days. **Days**, **Weeks** and **Months** replace the range picker on that tab. Weeks run Monday to Sunday. A week or month opens the sessions that ran in it, each with only its cost in that period, plus the number of active days.
- The day, week or month you're in is green in Records, with a TODAY, THIS WEEK or THIS MONTH badge. When today is among the ten dearest days, the quick view adds "Dnes si #N v rebríčku všetkých čias".
- Bigger type across the dashboard: the tabs, the All / Claude / Codex switch and the other pickers. The same goes for the session, model and project tables, the Sessions lists and the total cards. Table columns are wider, and long figures in a card shrink rather than wrap.
- Checked: tests for week and month boundaries (Monday start, a week across the new year, a leap February), ranking, today's place and the key of the open record. Renders of the Records lists, a month, the Sessions tab, the header and the quick view at the narrowest window. A review checked every day from 2023 to 2031 against ISO weeks in Bratislava time with no mismatch. It found only Low items and one Medium (two behaviours without a test), and both are fixed. The sessions of a record now also start at Count from. Not checked: clicks in the running app.

## 1.17.0 (2026-11-23)

- **Records**, a new tab with the ten most expensive days. Click a day to see what each session spent on it. Then click a session to see its cost, tokens and models for that day alone. If part of the day's cost belongs to no session, a line says how much.
- Days well above average now get the same line in the quick view as days a little above it: "Už prejebávaš celkom dosť, vyzerá to fajn."
- Bigger type in the calendar: 16 pt day amounts in taller cells, larger day numbers, weekday names, header, day summary and banners. The week banner's average is now "Avg €X · N weeks", so it fits at the narrowest window.
- Checked: a test for the record days (order, ties by tokens, unpriced days), the build and all tests. Renders of the Records list, a day and a session from this Mac's data. The sessions of the top day add up to its total. Calendar renders at 880 pt, with and without the plan banner. A review with correctness, tests and silent-failure lenses found only Low items. Three were fixed: a day that left the top 10 reopened by itself, no note when sessions add up to less than the day, and the token tie-break untested. Not checked: clicks in the running app. The quick-view lines and the Records screens have no test of their own.

## 1.16.2 (2026-11-23)

- New lines in the quick view's verdict under today's amount, for every kind of day: nothing spent, well under, under, about and over the average, and a record. Each one now also says how far today is from the average, in money and in percent ("+4,20 € (+35 %) oproti priemernému pondelku"). The thresholds and the average are the same as before, and the verdict can now take three lines instead of two.
- Checked: the build and all tests pass. Not checked: the verdict has no test of its own, and the new lines weren't looked at in the running app.

## 1.16.1 (2026-11-16)

- **Add folder…** under Session folders now opens a window where you can type the folder's path (`~` works) instead of only picking it in Finder. **Choose…** still picks it, and the window lists folders with Claude Code sessions that EJAJ found on the Mac and doesn't read yet, each with its number of logs and an **Add** button. The search looks in the hidden folders of the home folder and in each app's folder in `~/.config` and `~/Library/Application Support`. It never lists what is inside another app's folder, because for some apps (Chrome, Brave) macOS would ask the user to allow access to that app's data. A typed path that doesn't exist, is a file, is relative, is too big or is already added is refused with the reason.
- Projects can be renamed. A project is named after its folder, which for some apps is a long hash. **Rename** next to the project's name, or Rename… on a right-clicked row, gives it your own name, and an empty name or **Use found name** goes back. Projects renamed to the same name count as one, also in Wrapped. Renaming or restoring such a project changes all of them, including those with no sessions in the range shown.
- Checked: tests for typed paths (with the reason for each refusal), the folder search (hidden folders, Claude-named subfolders, logs without a sessionId, Apple's folders, nothing found deeper inside an app's folder), renames, merged renames and restoring them. Renders of the window (found, empty, searching) and the Rename button and popover. On this Mac the search takes 0.03 s and the system log shows no privacy check. A review with correctness, security, reliability, tests and silent-failure passes, each finding above Low checked by a separate verifier. Confirmed and fixed: the search listed Chrome's and Brave's folders, which would have brought up macOS permission prompts; a merged project could split when renamed in a short range; two typed-path tests passed for the wrong reason; Choose… only filled the field, so Done could drop the folder. Not checked: typing in the window, the popover and the right-click menu weren't tried in the running app, the store wiring of renames has no test, and no real ChatCut folder was tried.

## 1.16.0 (2026-11-16)

- **Session folders** in the gear menu, for apps that run Claude with their own config folder instead of `~/.claude` (ChatCut, for example), whose tokens EJAJ never saw. **Add folder…** picks the folder, and its sessions then count as Claude everywhere: totals, calendar, projects and sessions. A folder with `projects` inside, or a hidden `.claude/projects`, is read through that. Any other folder is read whole. Each folder has a **Remove** item that also says how many log files the last scan found. When a folder has none or is gone, the dashboard says so. Folders too big to read every 30 seconds (the home folder, a disk, `~/Library`) are refused. `--snapshot` reads the same folders.
- Checked: tests for config folders, plain folders, a hidden `.claude`, a folder EJAJ already reads counted once, log counts for empty and missing folders (also from the cache) and which folders count as too big. A review with correctness, security, reliability, tests and silent-failure passes, each medium finding checked by a separate verifier. All three were confirmed and fixed: no limit on broad folders, `build/EJAJ --snapshot` reading another settings domain, and no feedback for a folder with no logs. Not checked: the menu and the folder picker were not clicked through in the running app, and no real ChatCut folder was tried.

## 1.15.0 (2026-11-12)

- Notifications, in Slovak like the quick view. **NOVÝ REKORD** when today costs more than any earlier day (once a day, after at least five earlier days of use). **Claude týždeň dôjde skôr** when the week's pace runs out before the reset, from half the limit on, and **Claude týždeň: 90 % minuté** at 90 % (each once a week). **EJAJ X je vonku** when a new version is on GitHub (once per version). What was sent is remembered across restarts, and a notice macOS couldn't show yet (no permission) comes again later. A click opens the dashboard; **Notifications** in the gear menu turns them off.
- **EJAJ Wrapped 2026**, from the gear menu or, in the Christmas season, a banner on Overview. Nine pages, one number at a time: the year's spend, tokens and days of use, what the cache saved, the biggest day, the projects and the session that cost the most, the model of the year, the weekday and hour you work hardest and the longest streak of days in a row. The last page is a card to copy for Slack or save as a PNG. In January it shows the year that just ended. On this Mac: €4,839 over 85 days, €31,209 saved by the cache, Opus 5.5, Thursdays at 14:00.
- Checked: tests for when each notice fires and that it fires once, the week's 50 % and 90 % edges, and the Wrapped figures (year filter, Count from on sessions, top day, models by cost with their requests, projects, busiest hour, streak across days, the cache saving, tokens of unpriced models, January's year). Renders of every Wrapped page and the card from the real logs. A review with correctness, tests and silent-failure passes; its findings were fixed: Wrapped projects ignored Count from and could exceed the year's total, notices were logged as sent before macOS allowed them, the year was fixed at launch, unpriced tokens went unmentioned and copy or save gave no feedback. The build was tried in the running app on this Mac before the release.

## 1.14.1 (2026-11-12)

- The Christmas lights are no longer cut off. Their frame was shorter than the lowest bulbs and their glow, so the bottom was sliced flat in the dashboard and the quick view. The frame now fits all of it, and the quick view grows by 18 pt for it.
- The twinkle no longer turns off a whole colour at once. Which bulbs dimmed followed their position, and so their colour: at each moment all the green ones, say, went dark, which looked like a dead bulb. Bulbs now dim in a scattered pattern, about one in five, and a dimmed bulb keeps some colour and glow.
- Checked: a test that over 200 steps every colour keeps a lit bulb and the dimmed bulbs keep moving. Captures of the dashboard in dark at 880 pt and of the quick view, with nothing cut off.

## 1.14.0 (2026-11-12)

- Christmas edition. A string of lights hangs across the top of the dashboard and the quick view, and a different set of bulbs dims every 0.7 seconds so the string twinkles. With Reduce Motion on in macOS the lights stay lit. The logo wears a Santa hat. In the calendar, today's date is on a red badge, the month's most expensive day has a gold star instead of the flame and 24 December has a present.
- It is on from 1 December to 6 January, Bratislava time. **Christmas edition** in the gear menu switches it on or off for good, or back to that season (Auto).
- Checked: tests for the season's edges (midnight into 1 December, the end of 6 January). Captures of the calendar in dark at 1200 pt, Overview in light at 880 pt and the quick view, from the real logs. The quick view grows 16 pt while the lights hang, so its button stays in view. The twinkling wasn't watched live, since a capture shows one moment.

## 1.13.1 (2026-11-12)

- Patterns with Today chosen shows only today: one larger tile per hour, in two rows of twelve, with its cost written in, darker for more spent. The current hour is ringed and the hours still to come are outlined. Above the tiles are today's total so far and the busiest hour; under them the hovered or current hour's cost, tokens and requests. Before, Today drew the whole week grid with a single lit row. 7 days and more keep the week grid.
- Checked: captures from the real logs in dark at 880 pt and light at 1200 pt. The build and all tests pass. This is the first version installed through the Update button: it was published while 1.13.0 still ran here. Hovering the tiles wasn't tried.

## 1.13.0 (2026-11-12)

- EJAJ updates itself from its GitHub releases. It checks when it starts and every 6 hours, and when a newer version is out, an **Update** button appears next to Refresh. A click shows what changed. **Install and restart** downloads the release, checks it, replaces the app and opens it again, with settings and history kept. **Check for updates** in the gear menu checks right away.
- Before installing, the download must match the SHA-256 checksum GitHub lists for it, be EJAJ of the offered version and have an intact signature. Older versions are never offered. If the replacement fails after EJAJ has quit, the old version comes back and the dashboard says why the next time it opens. EJAJ has to sit in a folder you can write to, such as /Applications. A copy run straight from Downloads says so instead of updating.
- New installs can start from the zip of the latest GitHub release instead of building from source; the README's first step says how. `scripts/publish.sh` publishes a version: it requires a clean, pushed `main`, packages again from that commit and uses the version's CHANGELOG entry as the release notes.
- Checked: tests for release parsing (drafts, prereleases, other tags, missing zips, plain http only from this Mac, malformed checksums), version order, the checksum, and the swap script run on real folders: it waits for the old process, replaces the bundle, cleans up, and on a failed copy puts the old one back and leaves the note. An end-to-end run against a local server: a wrong checksum was refused, a good 1.12.1 replaced a 1.12.0 copy, opened, and then reported itself as the latest version, with nothing left in the temporary folder. The live GitHub API answered correctly. A review with correctness, security, tests and silent-failure passes. The security pass found no way in through the swap script, a crafted zip, a downgrade or the http exception. Its findings and the two confirmed Medium ones were fixed: a failed swap now leaves a note, and an old error line no longer outlives a later successful check. The Update button and its window weren't clicked in the running app.

## 1.12.0 (2026-11-12)

- The dashboard has five tabs instead of two, each answering one question. **Overview** has the totals, the chart per day and the Models table. **Calendar** has the calendar with the day details and the Claude week banner, moved out of Overview. **Projects** is the former Analytics tab. **Sessions** and **Patterns** are new. The Platform and Range pickers apply to every tab. Calendar moves by month, so there the Range picker gives way to the Tokens/Cost switch for the day's hourly chart.
- **Sessions** opens with **Running now**: every session that sent a request in the last 10 minutes, with what it cost today, and in total if it started on an earlier day. Under it are the range's record sessions (most expensive, most requests, most tokens), and then all sessions across projects in one table with a Project column and a search on titles and projects.
- **Patterns** has a weekday by hour heatmap of the cost in the chosen range and platform, with each weekday's total on the right and each hour's total underneath. Hovering a square shows its cost, the average for one such day, its tokens and its requests. On this Mac the dearest hour of the last 30 days is Wednesday 16:00.
- Overview has a third card, **Cache saved**. It weighs the cheaper cache reads and the dearer cache writes against paying the input price for every cached token, and shows the net saving, the share of the bill it cut and the bill without the cache. For the last 30 days here that is €14,235, 89 % off a bill of €15,985.
- A new look throughout. The header has the EJAJ mark, the tabs, and rounded Refresh, settings and Archive buttons, and Refresh spins while it reads. The pickers are pills that slide to the chosen option. The chart per day uses smooth lines over a fading fill, with a dashed line and ringed points on the hovered day. The hourly bars are rounded. Under the token and cost totals, a thin bar splits them between Claude and Codex. Calendar days shade by the square root of their cost so that cheap days still show. Today has a dark badge, the month's dearest day a flame, and future days a dashed outline, and a Today button brings you back. The Models table has a share-of-cost bar for each model.
- Checked: tests for the cache saving and write premium (5-minute and 1-hour writes at their own rates, fast mode, unpriced models), the weekday by hour grid (Monday first, two hours of one day counted as one day, rows without an hour skipped), running sessions (the 10-minute edge, newest first, a clock ahead) and range edges. Captures of every tab from the real logs in dark and light at 880 and 1200 pt. A review with correctness, tests and silent-failure passes. Its one main finding, confirmed by a separate verifier, was a cost per hour in Running now that divided today's cost by a session's whole span, so a session resumed after days looked almost free. Running now shows today's and total cost instead. Smaller fixes: the Tokens/Cost switch for the calendar, a singular "Monday", the whole settings button clickable, and the unpriced-model note on Cache saved. The four missing tests the review found were added. Hover, the search field and clicks weren't tried in the running app.

## 1.11.0 (2026-11-12)

- The dashboard has two tabs, **Overview** (everything it showed before) and **Analytics**. Analytics opens on a **Projects** panel: what each project cost in the chosen range and platform, with a bar, its number of sessions and its tokens. Click a project for its cost, tokens and sessions, with a sortable table of sessions (title, start, length, tokens, cost). Click a session for its cost and token breakdown, start, last request, requests, folder and models. The tab you were on is remembered.
- A session is a Claude Code conversation with its subagents, or a Codex thread with the threads it spawned. Its project is the git repository around its latest working folder. A Claude Code worktree counts as its repository. Claude's and Codex's scratch folders are grouped as Scratch, temporary folders as Temporary. Titles are the Claude Code name you set or else the generated one, and the Codex thread name from `session_index.jsonl`. A rename there alone is picked up on the next refresh. Codex threads without a name stay "Untitled": Codex's other title is the first prompt, and EJAJ doesn't store prompts.
- Sessions are saved in `history.json` with their project's name and folder, not the full working path. An older `history.json` still opens, and the tab fills in after the first refresh.
- On this Mac that is 397 sessions across about 20 projects. Their cost and tokens add up exactly to the dashboard's totals: 7.67 B tokens, 51,570 requests, $5,438.46.
- Checked: tests for the project rules (repository root, subfolders, worktrees, home, scratch and temporary folders), session grouping with a subagent file, a Codex subagent under its root thread, title precedence, renames, the project from the latest folder whatever the file order, range edges, platform filter, unpriced models and the cache round trip. Renders of the projects list, a project and a session at 880 pt from the real logs. A review with correctness, tests and silent-failure passes. Its confirmed findings were fixed: list costs left out unpriced models without a `*`, and four behaviours had no test (each shown by reverting the code). One finding wasn't fixed: a Claude Code record without a session id would count on the dashboard but in no session. None of the 55,887 records here lacks one. Clicks and hovering in the running app weren't tried.

## 1.10.1 (2026-11-10)

- Claude Fable 5.2 has a price, so its requests count in the API cost. Before, they showed tokens but no cost. It costs $8 per million input tokens, $40 output, $0.20 for cache reads and $10 or $16 for 5-minute or 1-hour cache writes. Fast mode doubles all of it ($16 / $80), and US-only inference adds 1.1x on top as for the other Claude models. On this Mac that is 72 requests on 9 November, about $16.56.
- Checked: prices against Anthropic's pricing page on 10 November. Tests for each price category, fast mode and fast plus US-only, and the name "Fable 5.2". Swapping the two cache-write prices fails the tests. A snapshot of the real logs with the 72 requests. A separate review with correctness, tests and silent-failure passes. Its one finding was that the first test only checked the total, so it couldn't catch prices in the wrong order. That is now fixed. The running app's Models table was not opened.

## 1.10.0 (2026-11-06)

- The calendar has a **Claude week** banner above the grid: how much of the Claude plan's weekly limit is left, when it resets and where the week is heading at its pace so far. Red means the pace hits the limit before the reset, with roughly when. Orange means a good part of the limit would go unused. The per-model weekly limits and the 5-hour limit are on the right. It reads the same numbers as `/usage` in Claude Code, every 5 minutes, and a click reads them again.
- The numbers come from `api.anthropic.com/api/oauth/usage` with Claude Code's login from the Keychain. EJAJ renews an expired login through `platform.claude.com/v1/oauth/token` as Claude Code does and writes it back to the same Keychain item, unless Claude Code stored a newer one in the meantime. Neither endpoint is documented. Without a Claude Code login the banner says how to sign in. A failed read keeps the last numbers with their time.
- `scripts/render-calendar.sh` takes `plan`, `signedout` or `live` as a third argument to render the banner with sample numbers, the sign-in note or the real numbers.
- Only an expired login is renewed, and only when EJAJ can save the result. A 401 on a login that hasn't expired retries only with a newer login Claude Code stored, and otherwise shows the error. A response EJAJ doesn't recognise, or a Keychain error, keeps the last numbers and shows what went wrong instead of hiding the banner or asking you to sign in. `security` gets 15 seconds before EJAJ gives up (a locked keychain waits on its dialog). Numbers older than 10 minutes, or from before the weekly reset, say so.
- Checked: tests for the usage response (null windows, one window only, unknown shapes, booleans, values outside 0 to 100, both date formats), the week projection, its 12-hour start and the runs-out time, the login merge (missing or empty refresh tokens, no refresh lifetime, other Keychain keys kept, broken responses) and the account name in `security` output. Mutations of the fixed lines were caught by them. Renders of the banner and of the sign-in note at 880 pt. A probe against this Mac's Keychain read the account and, with Claude Code signed out (empty token), gave the sign-in note. A review with correctness, security, reliability, tests and silent-failure passes, each of its eight main findings confirmed by a separate verifier and fixed. The worst was a miscounted account name that would have thrown away every renewed login. After signing in, the real endpoint returned weekly 77 %, Fable 68 % and 5-hour 38 %, the same as `/usage`. Its per-model limits come only in a `limits` list (`weekly_scoped`), which EJAJ now reads, with a test on that response. A live render shows them. A token renewal was not tried, because the new login doesn't expire until midnight.

## 1.9.1 (2026-11-06)

- The dashboard can fill the screen. Its content was capped at 1200 pt wide, and macOS took that as the window's maximum width, so a double-click on the title bar or a drag of the edge stopped at 1200 pt. The cards, the chart, the calendar and the Models table now stretch to whatever width the window has.
- The dashboard also opens filling the screen between the menu bar and the Dock, on the display whose menu bar you clicked. Before, it opened at 1000 x 760 in the middle. It opens through a zoom, so a double-click on the title bar shrinks it to the size it had when you last closed it (1000 x 760 the first time) rather than 20 pt off the full screen. A dashboard that is already open keeps its size, and a minimized one comes back as it was.
- Count from in the gear menu leaves out everything before a chosen day. It offers the first record and every day of use after 30 or more idle days. On this Mac All time started with a one-minute Codex session on 1 October 2025, then nothing until 28 April 2026, so the chart was mostly empty months. With 28 April picked, the totals, the chart, the calendar and the quick view's comparison start there.
- `scripts/build.sh` also runs `build/window-tests`, which puts the real dashboard into a window and fails if it caps the window's width again. It needs a logged-in session, not SSH.
- Checked: tests for the Count from days (30 idle days count, 29 don't, the October clock change, two tools on one day) and the rows left out before it. The window test fails with the 1200 pt cap put back. The real dashboard view in a window built like EJAJ's. Before the fix its maximum content width was 1200 and a zoom (what the double-click does) gave 1200 x 1044 on the 1800 x 1044 visible area. After it, the zoom fills all of it, and a render at that size shows the full-width layout. A probe with the same open logic fills the screen on the first open and after a close, double-clicks to 1000 x 760 or to a size set before closing, and leaves an open window's size alone. A review with separate correctness, tests and silent-failure passes, its two main findings (the 20 pt double-click and the missing test) checked by separate verifiers. The installed app's dashboard was measured after opening it, but a real double-click in it was not tried.

## 1.9.0 (2026-11-05)

- Each request is priced on its own, with what makes it dearer than the list price: fast mode (2x on Opus 5.5, Opus 5 and Opus 4.8, 2x on GPT-6 and GPT-5.6, 2.5x on gpt-5.5), Haiku 5.5 prompts over 100K tokens (5x), OpenAI prompts over 272K (2x input, 1.5x output), US-only inference (1.1x) and web searches ($10 per 1,000). On this Mac it mostly shows in Codex's priority tier, which ran through much of August and September: the API cost up to 4 November goes from $4,018 to $4,736.
- Codex logs the tier in a settings snapshot before each turn, and builds before 0.163 skip the first turn. A Codex log now starts in its first snapshot's tier, and a spawned subagent without snapshots runs in its parent's tier at spawn time. That is about $120 of the difference above.
- Sonnet 5.5 cache reads cost $0.10 per million tokens (0.05x input), down from the $0.20 EJAJ had.
- Codex sessions in `~/.codex/archived_sessions` count now (10.2M tokens here, from August and October). So do `~/.config/claude/projects`, `$CLAUDE_CONFIG_DIR` and `$CODEX_HOME` when they exist.
- pricing.json is checked more strictly: true, false and negative prices are rejected, unknown keys inside `longContext` too, and every broken entry is named instead of only the last one. `--snapshot` reads pricing.json like the app.
- The token and cost cards split into input, cache write, cache read and output, plus web searches when there were any.
- In euros, the dashboard and the quick view show the dollar amount and the ECB rate under the cost. The right-click line and the tooltip add the dollar amount in brackets.
- pricing.json takes `fast`, `longContext`, `usOnlyMultiplier` and `webSearch`. Edit prices writes them out for every bundled model.
- Checked: tests for every modifier, the collector tiers, Codex start tiers and subagents, the new pricing.json keys, the seeded file and the extra folders, with mutations of the new code caught by them. A snapshot of the real logs compared day by day with one from 1.8.1. Renders of the cards, the quick view and the calendar at 880 pt. Prices checked against Anthropic's and OpenAI's pricing pages. A review with separate correctness, tests and silent-failure passes, and its main finding (the Codex first-turn and subagent tier) checked against the logs. The running app was not clicked through.

## 1.8.1 (2026-11-04)

- The calendar day detail has a second banner for the selected day's Monday to Sunday week. It shows the week's cost, its level and the difference against the 12 weeks before it, plus the average full week. Weeks with no cost are left out.
- A week that is still running is compared with the same days of earlier weeks (Mon-Wed against Mon-Wed), so half a week isn't judged against full ones.
- Checked: tests for running, finished, future and empty weeks. A render at the 880 pt minimum width shows both banners on one line. Clicking other weeks in the running app was not tried.

## 1.8.0 (2026-11-04)

- Clicking a calendar day shows how its API cost compares with the same weekday over the previous 12 weeks, or with the previous 30 days when that weekday has no history yet. The banner gives a level (Way above, Above, Average, Below or Way below average), the difference in money and percent, the average and how many days it covers.
- Checked: tests for the weekday and 30-day averages. A render of today's banner.

## 1.7.0 (2026-10-31)

- Calendar panel: a month grid with every day's API cost, shaded by its share of the month's highest day. Clicking a day shows its totals per provider and its hour-by-hour chart. Hourly rows are now kept for every day.
- `-D CALENDAR_ONLY` builds a debug binary that shows only the calendar, for screenshots.
- `build.sh` fails loudly on compiler errors. Before, it could report a stale binary as built.

## 1.6.0 (2026-10-30)

- Sources formatted with swift-format (2 spaces, 120 columns).
- Model display names such as Opus 5.5 and GPT-5.6 Sol.
- Prices can be overridden in `~/Library/Application Support/EJAJ/pricing.json`, either as bare rates or as dated entries. The file is reloaded on every refresh and errors show in the dashboard.
- Gear menu: currency (EUR by default, converted at the ECB rate), appearance, Launch at login, Edit prices.
- Models table: Cache hit column and sortable Requests. The Today range shows an hour-by-hour chart.
- Codex tokens reported before the first `turn_context` now count for that session's model.

## 1.5.0 to 1.5.2 (2026-10-22)

- One-screen dashboard with provider and range pickers, totals, a per-day chart and the Models table.
- Archive button that runs `~/projects/token-archive/archive.py`.
- The Models table sorts by any column.

## 1.4.1 (2026-10-15)

- Reads Codex `.jsonl.zst` rollouts through a statically linked libzstd 1.5.7.
