---
name: check-limits-layout
description: Render EJAJ's Limits tab, for Claude and for Codex, to PNGs and look at them. Use after changing LimitsView, the weekly windows (limitWeeks, codexLimitWeeks), the Codex limit readings in the collector, or anything the tab displays, to confirm the rows and cards are right and text fits, without clicking through the running app.
---

# Check the Limits tab

```bash
scripts/render-limits.sh                       # build/limits-claude.png and build/limits-codex.png, 880 pt wide
scripts/render-limits.sh build/limits 1200     # wider
scripts/render-limits.sh build/limits 880 fresh   # read the agents' logs now instead of the cached history
```

The script compiles `scripts/render-limits.swift` with the four files in `Sources/`. It loads the cached history from `~/Library/Application Support/EJAJ/history.json` and the Claude week peaks the app keeps in its defaults (`local.tadeas.ejaj`, key `weekPeaks`), then renders `LimitsView` once per provider with `ImageRenderer` at 2x. Open the PNGs with the Read tool.

- The cached history has the Codex peaks only once an app with this code has refreshed. After a change to how the collector reads them, use `fresh`, which reads every log (a minute or more on this Mac).
- The Claude plan isn't read, so the current Claude week is anchored on the last stored peak, as the app does before its first read.
- The numbers are real data from this Mac. Don't commit renders.
- Hover help and the Claude / Codex switch itself don't exist in a render. Say so when you report a visual check.

## Codex limit readings

Fixtures only hold the shapes you thought of. When you change how the collector reads `rate_limits`, check the result against this Mac's real logs (read-only; `.jsonl.zst` files need `zstd -dc`), and compare the rows with the raw readings. What the logs showed when the Codex view was built:

- Each `token_count` event carries `rate_limits` with `primary` and `secondary` windows. The weekly one has `window_minutes` 10080; a plan with a 30-day window has no weekly one. `resets_at` jitters by a second between readings of one window.
- At 0 % Codex reports a reset a week from the moment it is asked, for a window that hasn't started. Those readings are dropped.
- GPT-5.3 Codex Spark has its own limit. Other sessions log it as `limit_id: "codex_bengalfox"`, and Spark's own sessions log it under `"codex"`, the plan's id, so the model of the session decides. Spark's usage stays out of the plan's weeks too, or the cost of a whole limit comes out high. `hasOwnCodexLimit` in `Sources/Plan.swift` is the one place that names such models.
- Windows start at the first use and OpenAI often resets them early, so Codex windows overlap or leave gaps. `codexLimitWeeks` builds the rows from the resets instead of stepping back 7 days.
