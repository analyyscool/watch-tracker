# Lifecycle states (Move back / On Hold / Trial) and daily-use fixes — design

Approved by Karl 2026-12-13. Size: project, built in three phases.

## Intent
Karl uses the tracker daily. Starting an item by accident can't be undone, there is no way to park something, and several tabs mislead or reload slowly. Fix those and add the missing lifecycle states.

## Goals
- Undo an accidental "Start" without losing progress.
- Park items (On Hold) with progress saved; resume later.
- Optional Trial when starting an item, with a commit/decide popup.
- Stats, Calendar and News stop misleading; cards stop shifting under the cursor.

## Non-goals / anti-goals
- No separate "parked" table. No manual `supabase-write` insertion of rows to make Calendar/News detection look right (see CLAUDE.md: fix the algorithm).
- Nothing that silently loses progress.

## Approaches
1. **New values on `list_status` (chosen):** add `trial`, `on_hold`; add `trial_limit`. Progress already lives on the row.
2. Separate parked table — breaks stats and Together scope.
3. Boolean flags on Watching — every filter must remember to exclude them.

## Phase 1 — fixes
- Books: confirm total/current-page clamping both ways (already clamped at index.html ~8236-8256); add a test.
- Stable card order while stepping progress (lists sort by `lastUpdated`, so each click bumps the card). Keep order frozen until the tab re-renders / is left.
- Stats: split in-progress from completed (tiles, category split, genres); stop counting reading/watching as finished.
- Calendar mismatch (Seven Knights appearing for a tracked "Kingdom"): diagnose against live AniList first, then tighten title matching in `fetchAniListUpcomingEpisodes`. Fix the detection, not the data.
- News "no air date yet" for items that have a date (Sakamoto Days S3, Fable S2): diagnose live, fix detection.
- Calendar/News: render cached results immediately, refresh in the background.

## Phase 2 — Move back and On Hold
- "Move back" on every Watching/Reading card: sets status to `watchlist` (shows) / `plan_to_read` (media), keeps progress, confirms when progress > 0.
- On Hold section on Watching and Reading tabs, progress shown; "Resume" returns to watching/reading with progress intact.
- Stats count On Hold separately.

## Phase 3 — Trial
- Start offers "Start watching" / "Start as trial". Default limit 3 episodes (shows), 3 chapters (manga/manhwa/webnovel), books ~10% of pages capped at 50; editable at start.
- Trial card shows a badge (e.g. "Trial 2/3") and a "Decide now" button.
- Popup at the limit or on "Decide now": Keep watching / Put on hold / Drop (back to list) / Not for me. Dismissing leaves it a trial; popup returns on next update.

## Constraints
- `list_status` may have a DB check constraint, and `trial_limit` is a new column. Check first; any production migration needs Karl's confirmation before running.
- Verify UI changes against the real served page with mocked Supabase writes, not prod data.

## Left to the builder
Exact UI placement/styling, popup copy, migration SQL, how "frozen order" is implemented.
