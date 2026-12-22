# EJAJ

A macOS menu-bar app that counts the tokens Claude Code and Codex use on this Mac and shows what they would cost at standard API prices. It reads the session logs both tools already write, and those stay on the Mac. The only things EJAJ fetches are the daily ECB exchange rate and, when Claude Code is signed in, the limits of your Claude plan.

![Calendar panel with the day and week banners](docs/calendar.png)

The cost is what the same tokens would cost on the API. It is not a bill. If you pay for a subscription, think of it as how much use you got out of it.

Requires an Apple Silicon Mac with macOS 13 or later.

On macOS 26 and later the dashboard and the quick view sit on frosted glass, with see-through cards and Liquid Glass controls, and tabs, figures and help cards move when they change. With Reduce Motion on they only fade. Earlier macOS versions keep the solid look.

## Tutorial

### 1. Build and install

The quickest way is the zip from the [latest release](https://github.com/tadeaskaminsky/ejaj/releases/latest): unzip it, move `EJAJ.app` to `/Applications` (or any folder you can write to) and open it. The app is signed ad hoc, not notarized, so macOS blocks it the first time. Allow it with Open Anyway in System Settings > Privacy & Security. Later versions install from inside the app (see Updating), without that step.

To build it yourself you need the Xcode command line tools (`xcode-select --install`). No Xcode project is involved.

```bash
git clone https://github.com/tadeaskaminsky/ejaj.git
cd ejaj
scripts/package.sh
```

That builds the app, runs the tests and leaves `build/EJAJ.app` plus `build/EJAJ-macOS.zip`. Move the app wherever you keep it, for example:

```bash
ditto build/EJAJ.app /Applications/EJAJ.app
open /Applications/EJAJ.app
```

The app is signed ad hoc, not notarized. That's fine on the Mac that built it. A copy from the zip on another Mac gets blocked the first time. Allow it with Open Anyway in System Settings > Privacy & Security.

### 2. The menu-bar icon

EJAJ has no Dock icon. It lives in the menu bar as a small waveform.

- **Click** it for the quick view: today's cost, tokens per tool and a verdict comparing today with the same weekday over the past 12 weeks, with the difference in money and percent. The quick view is in Slovak, on purpose. Under the figures, **LIMITY CLAUDE** shows the 5-hour session limit and the weekly limit, each with what it is at and either when it runs out at your pace or that it lasts to the reset and where it ends. EJAJ reads the limits every 5 minutes and keeps the last 7 days of readings. The session goes by the last 45 minutes, since work comes in bursts. The week goes by the faster of the week so far and the last 24 hours. Under each limit, "Celý limit ≈ 108.0 M tokenov (937.6 k output)" estimates how many Claude Code tokens a whole limit holds. It compares the tokens of each whole hour of the last 7 days with how far the limit rose in it, and needs at least 20 points of the session or 5 of the week to show. Use on claude.ai or in the desktop app raises the limit without adding Claude Code tokens, so the estimate errs low. Hours that end at 100 % don't count, because the figure stops there. When the session limit would run out within 30 minutes, a notification says when, once per 5-hour window. The **?** next to its title swaps the figures for a short card on what they mean. The card shows by itself the first time you open the quick view. In euros, a small line under the amount gives the same cost in dollars and the ECB rate used, so you can hold it against a USD price list or another tool.
- **Right-click** it for a line with today's cost (with dollars in brackets when you count in euros) and tokens, then Open EJAJ, Refresh data, Archive to GitHub, Launch at login and Quit.
- **Dashboard** in the quick view (or `⌘O`) opens the main window. It fills the screen between the menu bar and the Dock, on the display whose menu bar you clicked, and the content stretches to the full width. A double-click on the title bar shrinks it to the size it had last time (1000 x 760 at first), and another one fills the screen again. Each time you open it, it fills the screen.

The data refreshes every 30 seconds. The first scan of a long history can take a few seconds, and after that only changed files are read again.

### 3. The dashboard

The switch next to the EJAJ mark picks the tab: **Overview**, **Calendar**, **Projects**, **Sessions**, **Records**, **Patterns** or **Limits**. The window remembers the last one. Each tab has a short help card that shows by itself the first time you open that tab, and after that from the **?** button. When EJAJ can't read your Claude limits, an orange chip joins them: **Sign in to Claude** opens Terminal on Claude Code's sign-in, and **Limits unavailable** shows the error with a retry. On the right are ?, Refresh (hover it to see when the logs were last read; it turns only while a read you asked for runs), the gear menu and Archive.

The two pickers under it decide what every tab shows. **Platform** is All, Claude or Codex. **Range** is Today, 7, 30 or 90 days, or All time. The Calendar tab moves by month, so it has no Range picker. Limits counts all time and has its own Claude / Codex switch in place of Platform, so it has neither.

Overview has the token, API cost and cache totals and a chart per day (per hour for Today). The Tokens/Cost switch above the chart picks what it measures. Hover the chart to see a day's figures underneath. With both platforms shown, a thin bar under each total splits it between Claude and Codex. If a model has no known price, the API cost card says how many tokens that leaves out.

Both total cards split their number into input, cache write, cache read and output. Most tokens are cache reads, usually over 90 %, and they cost a fraction of fresh input, so the token count alone says little about the bill. The cost card shows what each category adds up to, plus web searches when there were any. In euros it also gives the dollar total and the ECB rate under the big number.

**Cache saved** is what the prompt cache took off the bill. Cache reads cost a fraction of fresh input, and cache writes cost a bit more, so the card weighs both against paying the input price for every cached token. It shows the net saving, the share of the bill it cut, the two parts, and what the bill would have been without the cache.

The **Models** table lists every model with its tokens, requests, cache hit rate (the share of prompt tokens served from the cache), its share of the cost and the API cost. The bar is scaled to the most expensive model. Click a column header to sort, and click again to flip the order.

### 4. The calendar

The Calendar tab shows one month. Each day has its tokens or its API cost, whichever **Tokens** and **Cost** in place of the Range picker say, and the day's hourly chart follows the same switch. Darker days used more, the month's biggest day has a flame, and today's date is on a dark badge. With both platforms shown, a thin bar under a day's figure splits it between Claude and Codex. In Cost, a `*` means the day includes tokens of models without a price. The day and week banners compare cost either way. Use `‹` and `›` to change the month, and **Today** to come back.

Above the grid, **Claude week** shows how much of your Claude plan's weekly limit is left, the same numbers as `/usage` in Claude Code. It gives the share left, when the week resets and where the week is heading ("on pace for 83%"). The pace is whichever is faster, the week so far or the last 24 hours, so a heavy day warns early; "(24 h pace)" says when the last 24 hours set it. When that pace would hit the limit before the reset, the banner turns red and says roughly when it runs out. Orange means a good part of the week's limit would go unused. On the right are the per-model weekly limits (Fable, for example) and the 5-hour limit, with "out ~16:01" when the 5-hour limit runs out before its reset. The numbers are read every 5 minutes, and a click on the banner reads them again. Hovering it also says roughly how many Claude Code tokens a whole week holds, as in the quick view.

The banner uses Claude Code's login from the Keychain (the "Claude Code-credentials" item), so it needs Claude Code signed in on this Mac: run `claude` in Terminal, then `/login`. The Claude desktop app keeps its own login, which EJAJ can't use. When the login has expired, EJAJ renews it the way Claude Code does and saves the new one back to the Keychain, so Claude Code keeps working with it. The endpoint and the renewal aren't documented by Anthropic and can change. If a read fails, the banner keeps the last numbers and says when they are from. On an API-key login there are no plan limits and the banner stays hidden.

Click a day to see its totals per tool, its hour-by-hour chart and two banners:

- **Day** compares the day with the same weekday over the 12 weeks before it, for example this Wednesday against the average Wednesday. When there are no earlier Wednesdays yet, it uses the 30 days before instead.
- **Week** compares the day's Monday to Sunday week with the 12 weeks before it. While a week is still running it is compared with the same days of earlier weeks. On a Wednesday that means Mon-Wed against Mon-Wed, so you don't see "way below average" every Monday morning. On the right is the average full week.

Both banners use the same scale. Way above average is 1.5x or more, Above is over 1.1x, Average is 0.9x to 1.1x, Below is 0.5x to 0.9x, and Way below is anything less. Days and weeks with no cost at all are left out of the averages. The Platform picker applies to the calendar too, so with Claude selected you compare Claude with Claude.

### 5. Projects, Sessions, Records, Patterns and Limits

**Projects** lists what each project cost in the chosen range and platform, most expensive first. A bar shows how it compares with the top project. Under each name you see how many sessions it had and how many tokens they used. Hover a row to see the project's folder.

A project is named after its folder, which for some apps is a long hash. **Rename** next to the project's name (or Rename… when you right-click its row) gives it a name of your own. Leave the name empty, or click **Use found name**, to go back. Projects renamed to the same name count as one. The names are kept on this Mac and apply everywhere, Wrapped included.

Click a project to see its cost, tokens and sessions, and a table of its sessions with when each started, how long it ran from the first request to the last, its tokens and its cost. Click a column header to sort. Click a session for its own breakdown: cost and tokens per category, start, last request, number of requests, folder and the models it used. The links at the top take you back.

A session is one Claude Code conversation with its subagents, or one Codex thread with the threads it spawned. Its project is the git repository around the folder it last worked in, so a session in a subfolder or in a Claude Code worktree (`.claude/worktrees/…`) counts toward the repository. A folder outside any repository is its own project. Claude's and Codex's scratch folders are grouped as **Scratch**, and temporary folders as **Temporary**. Projects with the same folder name count as one.

Titles are the ones you see in the apps: the name you gave a Claude Code session or else the one it generated, and the Codex thread name. Codex threads without a name show as "Untitled" with the start of their id. With a range other than All time, a session that started earlier counts only its days inside the range, and its page says so. A `*` next to a cost means it leaves out tokens of models without a price.

**Sessions** starts with **Running now**: every session that sent a request in the last 10 minutes, with what it cost today, and for a session that started on an earlier day also what it cost in total. Running now ignores the range picker. Under it are the range's record sessions (most expensive, most requests, most tokens), and then every session across projects in one table with its project. Type in the search field to find sessions by title or project. A click on any of them opens the session.

**Records** lists the ten most expensive days, weeks or months, picked with **Days**, **Weeks** and **Months** where the range picker usually is. Weeks run Monday to Sunday. Records ignore the range but start at Count from like everything else, and the Claude and Codex switch still applies. The day, week or month you're in is green with a TODAY, THIS WEEK or THIS MONTH badge, and when today is among the ten dearest days the quick view says which place it holds. Click a record for its cost, tokens and a table of the sessions that ran in it, each with only what it cost then. If part of the cost belongs to no session, a line under the table says how much. Click a session to see its breakdown for that period alone. The Sessions tab shows the whole session.

**Patterns** shows when in the week the money goes. Each square is one hour of a weekday, darker for more spent in the chosen range. On the right is each weekday's total, and under the grid each hour's total. Hover a square for its cost, the average for one such day, its tokens and requests. With Today chosen, Patterns shows only today instead: one larger tile per hour with its cost written in, the current hour ringed and the hours still to come outlined.

**Limits** has one row per weekly limit, from one reset to the next, newest first, so you can see what each week of the plan went through. A switch at the top picks Claude or Codex, one at a time, and it opens on Claude. Each row gives the Claude Code (or Codex) tokens and API cost of that week, how far the limit got, and what a whole limit (100 %) cost at that week's rate. The week you're in is green, and its limit is where it stands now. EJAJ keeps the highest reading of each week from the first day it reads the limit (and the 7 days of readings it already has), so earlier weeks say "not read" in place of a percentage and have no whole-limit figure. The cards on top give the average finished week, the average peak and the median cost of a whole limit. The tab counts all time from Count from, so it has no Platform or Range picker. The weeks are counted back from the current reset in steps of 7 days. When Anthropic moves the reset to another day, EJAJ uses the resets it stored to keep the earlier weeks on the boundaries they really had. An early reset that cuts a week short leaves the plain 7-day steps. Use on claude.ai or in the desktop app also fills the limit without adding Claude Code tokens, so the whole-limit cost errs low.

For Codex, EJAJ reads the limit from Codex's own logs, which record it with every answer, so Codex weeks have a percentage as far back as the logs hold one. Codex starts a weekly window at the first use after the last one ran out and sometimes resets one early, so its rows follow the resets in the logs: a week can be shorter than 7 days, and a stretch with no reading gets plain 7-day weeks. It shows the plan's limit only: a model with a limit of its own, such as GPT-5.3 Codex Spark, is left out, as are its sessions. Codex cloud tasks also fill the limit without leaving local logs.

**Notifications.** EJAJ tells you, in Slovak like the quick view, when today becomes your most expensive day ever (once a day, after at least five earlier days of use), when the Claude week is on pace to run out before it resets (from half the limit on) and when it is 90 % used (each once a week), and when a new EJAJ is out (once per version). macOS asks for permission the first time; a notice it couldn't show comes again once you allow them. A click opens the dashboard. **Notifications** in the gear menu turns them off.

**EJAJ Wrapped.** **EJAJ Wrapped 2026…** in the gear menu opens the year in pages: what you spent and on how many tokens, what the prompt cache saved, your biggest day, the projects and the session that cost the most, your model of the year, the weekday and hour you work hardest and your longest run of days in a row. Use the arrows or ← and → to page through. The last page is a card to share: **Copy image** puts it on the clipboard for Slack, **Save image…** saves a PNG. In the Christmas season a banner on Overview opens it too, and in January it shows the year that just ended. Count from applies, and tokens of models without a price are named, not priced.

**Christmas edition.** From 1 December to 6 January a string of twinkling lights hangs across the top of the dashboard and the quick view, the logo wears a Santa hat, today's date is on a red badge, the month's biggest day gets a gold star instead of the flame and 24 December a present. Switch it on or off any time with Christmas edition in the gear menu. With Reduce Motion on in macOS, the lights stay lit instead of twinkling.

### 6. Settings

The gear icon in the dashboard has the settings.

- **Currency**: EUR (default, converted at the daily ECB rate) or USD.
- **Appearance**: Dark, Light or System.
- **Count from**: leaves out everything before the day you pick. Next to the first record it offers every day you came back after 30 or more days without use, so a lone test session months before you started for real doesn't stretch All time. The totals, the chart, the calendar and the quick view's comparison all start on that day, and with All time selected the dashboard says so under the pickers.
- **Session folders**: for apps that run Claude with their own config folder instead of `~/.claude`, so their sessions don't show up otherwise. **Add folder…** opens a window where you type the folder's path (`~` works), pick it with **Choose…**, or add a folder EJAJ found. The search looks for folders with Claude Code sessions that EJAJ doesn't read yet and lists them with their number of logs: in the hidden folders of your home folder and one level inside them, and in each app's folder in `~/.config` and `~/Library/Application Support`, where it checks only for a `projects` folder directly inside or in a Claude-named subfolder (`.claude`, `claude`, `claude-code` and similar). It never lists what is in an app's folder there, because macOS guards some of them (Chrome's, for example) and would ask you to allow EJAJ access to that app's data. When a folder has a `projects` folder inside (a config folder like `~/.claude`), or a hidden `.claude/projects`, EJAJ reads only that. Any other folder is read whole, with its subfolders except hidden ones. EJAJ reads it right away, and its sessions count as Claude everywhere. Each added folder has a **Remove** item in the same menu, which also says how many log files the last scan found there. When a folder has none, or no longer exists, the dashboard says so at the top. Folders too big to read every 30 seconds, such as the home folder, a disk or `~/Library`, are refused.
- **Launch at login**: registers EJAJ as a login item. It shows up in System Settings under General > Login Items.
- **Edit prices (pricing.json)**: opens `~/Library/Application Support/EJAJ/pricing.json`, creating it with the bundled prices the first time.

GPT-6.3 Astra and GPT-6.2 Astra both cost $8 for input, $0.40 for cache reads, $10 for cache writes and $40 for output per million tokens at standard API rates. See [OpenAI's pricing page](https://developers.openai.com/api/docs/pricing).

Opus 5.6 and Sonnet 5.6 cost the same as Opus 5.5 and Sonnet 5.5. See [Anthropic's pricing page](https://platform.claude.com/docs/en/about-claude/pricing).

Prices are in USD per million tokens, in this order: input, cache read, cache write, output, 1-hour cache write. A model can have one list of rates, or a list of dated entries that each apply from that day on:

```json
{
  "claude-opus-5-5": [4, 0.2, 5, 20, 8],
  "gpt-6.1-sol": [
    { "from": "2026-01-01", "rates": [2, 0.2, 2.5, 10, 4] },
    { "from": "2026-10-01", "rates": [2, 0.1, 2.5, 10, 4] }
  ]
}
```

Some requests cost more than the list price, and EJAJ prices each request on its own:

- **Fast mode.** Claude Code writes `"speed": "fast"` on the response. Codex writes `"service_tier": "priority"` (EJAJ takes `"fast"` too) in a settings snapshot before each turn, except before the first turn in builds older than 0.163. So a Codex log starts in the tier of its first snapshot, and a subagent without one runs in its parent's tier at the time it was spawned. Fable 5.2, Opus 5.6, Opus 5.5, Opus 5 and Opus 4.8 cost 2x. GPT-6 and GPT-5.6 cost 2x, gpt-5.5 2.5x.
- **Long prompts.** Haiku 5.5 costs 5x once a prompt passes 100,000 tokens, cache reads and writes included. OpenAI charges 2x input and 1.5x output past 272,000.
- **US-only inference.** `"inference_geo": "us"` costs 1.1x on every Claude rate.
- **Web search.** $10 per 1,000 searches, on top of the tokens.

These live in the same file. The object form takes `rates` (either form above), `fast` and `longContext`. Leave out what you don't change: a model keeps its bundled modifiers otherwise, and `"longContext": null` removes the premium. Two keys set the flat prices:

```json
{
  "claude-haiku-5-5": {
    "rates": [0.1, 0.01, 0.125, 0.5, 0.2],
    "longContext": { "above": 100000, "input": 5, "output": 5 }
  },
  "claude-opus-5": { "fast": 2 },
  "usOnlyMultiplier": 1.1,
  "webSearch": 0.01
}
```

Edit prices writes all of this out the first time, with every bundled model. From then on the file's values win, so a price a later EJAJ corrects stays as the file has it until you change it there or delete the file. Save the file and the next refresh picks it up. If an entry is broken, the dashboard names the model and that model keeps its bundled price and modifiers. The other entries still apply.

### 7. Archive (optional)

The Archive button runs `~/projects/token-archive/archive.py`, a separate script that saves a snapshot of the counts and pushes it to a git repository. If that script doesn't exist, the button says so and nothing else happens.

### 8. Updating

EJAJ checks the GitHub releases when it starts and every 6 hours. When there is a newer version, an **Update** button appears next to Refresh. Click it to see what changed, then **Install and restart**. EJAJ downloads the release, checks it against the SHA-256 checksum GitHub lists for the file and that it really is EJAJ of that version with an intact signature, replaces itself and opens again. Your settings and history stay. If the replacement fails, the old version stays and the dashboard says why when it opens. **Check for updates** in the gear menu checks right away.

The app has to sit in a folder you can write to, such as `/Applications` on an admin account. If it runs straight from Downloads, macOS may run it from a read-only copy, and the update says so; move it to `/Applications` first.

If you build from source, pull and package again. To replace the copy you run and restart it in one step:

```bash
git pull
scripts/package.sh --install /Applications/EJAJ.app
```

`--install` only replaces a bundle whose identifier is EJAJ's, so a wrong path fails without deleting anything.

## Where the numbers come from

- **Claude Code**: `~/.claude/projects/**/*.jsonl`, `~/.config/claude/projects` and `$CLAUDE_CONFIG_DIR/projects` when they exist, plus the session folders added in the gear menu
- **Codex**: `~/.codex/sessions` and `~/.codex/archived_sessions` (plus the same folders under `$CODEX_HOME`), `.jsonl` and the compressed `.jsonl.zst` rollouts

EJAJ reads only the token counts, model names, timestamps and the fields that change the price (speed, service tier, inference geo, web search count) from those files, never prompts or tool output. For the Analytics tab it also reads each request's session id and working folder, the session titles, and Codex thread names from `session_index.jsonl`. It saves the project's name and folder with each session, not the full working path. Repeated records are counted once, also across folders, and a folder reached twice through a symlink is read once. The environment variables only count when EJAJ itself sees them, so for the app started from Finder or at login that is usually never. The last result is cached in `~/Library/Application Support/EJAJ/history.json` so the app opens with numbers straight away. Days are Europe/Bratislava days.

## Development

```
Sources/        main.swift (app, menus, icon), Models.swift (collector, pricing, averages), Plan.swift (Claude plan
                limits, Keychain login), Views.swift (SwiftUI)
Tests/          Tests.swift (collector, prices, calendar math) and WindowTests.swift (needs SwiftUI and a
                window server), plain executables of preconditions
Vendor/zstd/    static libzstd 1.5.7 (BSD licence in Vendor/zstd/LICENSE)
Resources/      Info.plist and AppIcon.icns
scripts/        build.sh, package.sh, render-calendar.sh, render-limits.sh
.claude/skills/ build-and-test, release, check-calendar-layout, check-limits-layout
```

- `scripts/build.sh` builds `build/EJAJ` and runs the tests.
- `scripts/render-calendar.sh` renders the calendar from your cached history to `build/calendar.png`, which is handy for checking that the banners fit. An argument after the width adds the Claude week banner: `plan` with sample numbers, `signedout` with its sign-in note, `live` with your real numbers. The days show tokens, as with **Tokens** picked; add `cost` for money.
- `scripts/render-limits.sh` renders the Limits tab for Claude and for Codex to `build/limits-claude.png` and `build/limits-codex.png` from your cached history. Add `fresh` after the width to read the logs now instead.
- `build/EJAJ --snapshot out.json` writes what the collector found as JSON, without starting the app.

The version lives in `Resources/Info.plist`, and the history is in [CHANGELOG.md](CHANGELOG.md). If you work on this with Claude Code, the skills in `.claude/skills` cover building, releasing and checking the layout of the calendar and the Limits tab.
