# Lifecycle States and Daily-Use Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the misleading/slow/jumpy behaviors Karl hit in daily use, then add Move back, On Hold, and optional Trial states.

**Architecture:** Single-file app (`index.html`, vanilla JS, Supabase). New states are new values of the existing Postgres enums `list_status` (shows) and `written_media_status` (written_media) plus a `trial_limit` int column on both tables. Progress already lives on each row, so Move back / Hold / Resume only change the status.

**Tech Stack:** Vanilla JS in `index.html`, Supabase (PostgREST + Postgres enums), AniList GraphQL, Playwright MCP for verification (no unit-test framework exists in this repo).

**Spec:** `docs/superpowers/specs/2026-12-13-lifecycle-and-fixes-design.md`

## Global Constraints

- Commits only when Karl asks (global CLAUDE.md); steps say "stage for review" instead of committing.
- Detection gaps (Calendar/News) are fixed in the algorithm, never by inserting a watchlist row (project CLAUDE.md).
- `shows` PK is `(id, scope)`; every show write must filter `.eq('id', id).eq('scope', activeScope)`.
- Verify UI against the real served page (`python -m http.server 8765`, Playwright profile has Karl's session) with Supabase **writes mocked** (see memory `playwright-mock-supabase-writes`). Never smoke-test render paths as read-only: `renderRatingsTab` triggers real mirror writes.
- Any Supabase migration touching production is run only after Karl confirms.
- Capture AniList quirk findings from Tasks 4-5 in the private `anilist-api-quirks.md` memory.
- Default Trial limits: 3 episodes (shows), 3 chapters (manga/manhwa/webnovel), books `max(1, min(50, round(0.1 * totalPages)))` pages; editable at start.
- Popup options exactly: Keep watching / Put on hold / Drop (back to list) / Not for me. Dismissing leaves status `trial`.

## Review Focus

- Total pages set below current page, or current page typed above total: both clamp, neither saves an invalid pair.
- Moving back an item with zero progress vs. progress: confirm only when progress > 0; progress preserved either way.
- Existing code that checks `listStatus === 'watching'` / `'reading'` (Calendar, News, Stats, affinity ranking, Together mirror) silently ignores `trial`/`on_hold` items or counts them as finished.
- A trial whose limit is at or above the item's total (3-episode limit on a 2-episode show, or a movie).
- Items in the Together scope or read-only scope (`canWriteScope` false): new buttons must not render.
- Held card order must not leak: switching tab, sort, filter or list resets it.

---

### Task 1: Stable card order while stepping progress

**Files:** Modify `index.html` — `loadShows` (~6987), `loadReading` (~8059), `bumpProgress` (~2991), `bumpChapter` (~8216), `setPage` (~8232), the sort/filter change handlers, tab/scope switch code.

**Interfaces:**
- Produces: `let heldOrder = { watching: null, reading: null }`; `holdOrder(key: 'watching'|'reading', ids: string[]): void`; `releaseHeldOrder(key?): void`; `applyHeldOrder<T extends {id}>(key, list: T[]): T[]` (held ids first in held order, any new ids appended in original order).

Root cause: default sort `pct` (and `updated`) re-sorts after every `+`, so the clicked card jumps.

- [ ] **Step 1:** In Playwright, open Watching with 2+ active shows at similar progress, click `+` on the first card twice, and record card title order via `browser_evaluate` before/after. Expected now: order changes (reproduces).
- [ ] **Step 2:** Implement the three helpers. `bumpProgress`, `bumpChapter`, `setPage` call `holdOrder` with the currently rendered ids before re-rendering. `loadShows`/`loadReading` pass `nonPinnedActive`/`nonPinnedReading` through `applyHeldOrder` after sorting.
- [ ] **Step 3:** Call `releaseHeldOrder()` on: sort select change, genre/studio filter change, top-level and sub-tab switch, scope switch, Mark Finished/Remove/Move back.
- [ ] **Step 4:** Re-run Step 1. Expected: order unchanged across clicks; after switching tab and back, order re-sorts by progress.

### Task 2: Page-total clamping verification

**Files:** Modify `index.html` `setTotalPages`/`setPage` (~8232-8262) and the input handlers (~8309-8320); no new files.

- [ ] **Step 1:** In Playwright (writes mocked, capture the PATCH body), on a book at page 120/300: set total to 100, assert body has `total_pages: 100, current_page: 100`; type current page 999, assert body `current_page: 300` (clamped to total).
- [ ] **Step 2:** If either assertion fails, fix the handler. Additionally show `showToast("Current page adjusted to N")` whenever a clamp changes the typed/stored value (my call, so a silent change isn't invisible).
- [ ] **Step 3:** Re-run Step 1; both pass and the toast appears.

### Task 3: Stats split in-progress vs. completed

**Files:** Modify `index.html` `renderStatsTab` (~9790) — category split (`categoryCounts`, `mediaCategoryCounts`), genre pools, tiles.

**Interfaces:** Consumes `activeWatching`, `completedWatching`, `allWatched`, `mediaReading`, `mediaCompleted`.

- [ ] **Step 1:** Category split and Top genres each get two figures per row: "in progress" and "completed", rendered as a stacked/two-value bar row (extend `barRows` to accept `{inProgress, completed}` per label; keep the single-number path for studios). Label the section "Category split (in progress / completed)".
- [ ] **Step 2:** Rename tiles so none ambiguously mixes states: "Watching" (active), "Completed", "Watchlist" already correct — verify counts only; same for Reading panel.
- [ ] **Step 3:** Playwright: open Stats Watching and Reading panels; assert category totals equal in-progress + completed counts from `fetchShows`/`fetchWrittenMedia` (compute via `browser_evaluate`).

### Task 4: Calendar false match (Seven Knights vs. "Kingdom")

**Files:** Scratch script in the session scratchpad; modify `index.html` `fetchAniListUpcomingEpisodes` (~4716) and its `stripEditionSuffixForSearch` call site.

- [ ] **Step 1:** Identify which tracked show produced "The Seven Knights of the Marronnier Kingdom" (`refreshCalendarEntries` entries via `browser_evaluate` on `calendarEntriesCache`, match `showId`). Run the exact AniList query from the function in a scratch script for that title and record which candidate was chosen and why (`releasing`/`scheduled`/`byDate[0]` branch).
- [ ] **Step 2:** Add a title-relatedness guard: a candidate is only accepted if its romaji/english/synonym titles share the tracked (edition-stripped) title as a whole-word prefix/substring after normalization, or it is reachable via the tracked show's AniList relation graph. Signature: `isRelatedAnimeTitle(trackedTitle: string, candidate: {title:{romaji,english}}): boolean`.
- [ ] **Step 3:** Scratch script asserts: `isRelatedAnimeTitle('Kingdom', Seven Knights…)` is false; `…('Kingdom', 'Kingdom 6th Season')` true; `…('The Apothecary Diaries', 'The Apothecary Diaries Season 3')` true.
- [ ] **Step 4:** Reload Calendar with force-refresh in Playwright (writes mocked); the Seven Knights entries are gone and all other prior entries remain.

### Task 5: News notices that already have an air date

**Files:** Modify `index.html` `checkNewSeasons` (~4056) / `checkAnimeSequel` (~4302); consume `calendarEntriesCache`/`getCalendarCache(scope)`.

- [ ] **Step 1:** Reproduce for The Fable S2 and Sakamoto Days S2/S3: query live AniList for each, record `status`, `startDate`, `airingSchedule`, and what the notice code concluded ("no air date yet"). Report to Karl which are genuinely undated (Sakamoto Days S3 may be).
- [ ] **Step 2:** Fix the notice: when AniList has `startDate` with year+month+day or a non-empty `airingSchedule`, the notice text shows the date ("Season 2 airs Jan 9") instead of "no air date yet"; when the Calendar cache already holds an entry for that title, link text "On your Calendar". "No air date yet" appears only when neither exists.
- [ ] **Step 3:** Playwright (writes mocked): load News with force; Fable S2 shows its date; any genuinely undated item still says no air date.

### Task 6: Calendar and News paint cached results immediately

**Files:** Modify `index.html` `renderCalendarTab` (~5204), `renderNewsTab` (~6947), helpers `getCalendarCache`, `updateCalendarRefreshUI`, `updateNewsRefreshUI`.

- [ ] **Step 1:** Calendar: before the network call, `await getCalendarCache(scopeAtStart)` and, if present (even stale), set `calendarEntriesCache` and render grid + upcoming list from it with no "Loading…" placeholder; show "Updating…" in `calendar-refresh-note` while `loadCalendarEntries` runs, then re-render. Keep the "Loading…" placeholder only when there is no cache at all.
- [ ] **Step 2:** News: render the last known notices/banners from the stored per-scope state before `checkNewSeasons`/`checkNewChapters` finish; a refresh then updates in place. (Read how notices are persisted first; if they only live in memory, persist the last rendered notice list per scope in localStorage under `newsNotices:<scope>`.)
- [ ] **Step 3:** Playwright: open Calendar twice; the second open shows entries within one frame (assert `#calendar-upcoming-list` has no "Loading…" text at t=0 via `browser_evaluate` right after clicking the tab).

### Task 7: Migration — new statuses and `trial_limit`

**Files:** Create `supabase/migration-lifecycle-states.sql`.

- [ ] **Step 1:** Write the SQL; each `alter type … add value` statement runs on its own (cannot share a transaction with use of the value):

```sql
alter type list_status add value if not exists 'trial';
alter type list_status add value if not exists 'on_hold';
alter type written_media_status add value if not exists 'trial';
alter type written_media_status add value if not exists 'on_hold';
alter table shows add column if not exists trial_limit integer;
alter table written_media add column if not exists trial_limit integer;
```

- [ ] **Step 2:** Show Karl the SQL and ask to run it in the Supabase SQL editor (the service key script can't alter types). Do not proceed to Task 8 until he confirms it ran.
- [ ] **Step 3:** Verify: `node scripts/supabase-write.mjs`-style read via curl from CLAUDE.md pattern with `select=trial_limit&limit=1` returns 200 on both tables.

### Task 8: Move back and On Hold

**Files:** Modify `index.html` — `fetchShows` (~2547) and `fetchWrittenMedia` (~2575) mappers (add `trialLimit`), `loadShows`, `loadReading`, card markup (~7072, ~8104-8116), global click handler (~3050, ~8294), `renderStatsTab`, plus every site that tests `listStatus === 'watching'|'reading'` (grep first).

**Interfaces:**
- Produces: `moveToList(kind: 'show'|'media', id: string): Promise<void>` (status → `watchlist`/`plan_to_read`, progress untouched; `confirm()` when progress > 0); `putOnHold(kind, id)`; `resumeFromHold(kind, id)` (status → `watching`/`reading`); button classes `.move-back-btn`, `.hold-btn`, `.resume-btn` with `data-id`/`data-media-id`.

- [ ] **Step 1:** Grep all `listStatus ===`/`list_status` filters; list each and its intended treatment in a comment block: Calendar and News/chapter checks include `trial`, exclude `on_hold`; affinity ranking and Together mirror unchanged; Stats per Step 5.
- [ ] **Step 2:** Add "Move back" and "Hold" buttons beside Remove on Watching and Reading cards (hidden when `!canWriteScope(activeScope)`).
- [ ] **Step 3:** Add an "On Hold" section (collapsible, below Completed) on Watching and on Reading, cards show title, progress ("E5/24" / "12/300p" / "Ch 40") and a Resume and Remove button.
- [ ] **Step 4:** Playwright (writes mocked, assert PATCH bodies): Move back an item at 0 progress → no confirm, body `{list_status:'watchlist'}`; at progress → confirm dialog, same body with no progress fields; Hold → `on_hold`; Resume → `watching`. Item appears/disappears in the right sections.
- [ ] **Step 5:** Stats: add "On Hold" tile to both panels; on-hold items are never counted as completed or in-progress.

### Task 9: Start as trial

**Files:** Modify `index.html` — `renderWatchlist` click handler (~3581), `renderToRead` (~3708-3730), `startRecommendationItemNow` (~9992).

**Interfaces:**
- Produces: `defaultTrialLimit(item: {category: string, totalPages?: number|null}): number` (rules in Global Constraints); `startItem(kind, item, { trial: boolean, limit?: number }): Promise<void>`.

- [ ] **Step 1:** Playwright `browser_evaluate` assertions on `defaultTrialLimit`: anime/western → 3; manga/manhwa/webnovel → 3; book 300 pages → 30; book 1000 → 50; book 8 → 1.
- [ ] **Step 2:** Replace the whole-row "→ start" click with a small start menu: "Start watching" / "Start as trial" (trial shows an editable limit field prefilled from `defaultTrialLimit`). Same for to-read rows ("Start reading" / "Start as trial"). Trial sets `list_status:'trial'` and `trial_limit`.
- [ ] **Step 3:** If the limit ≥ item total (episodes/chapters/pages), clamp to `total - 1` and if total ≤ 1 skip the trial option for that item.
- [ ] **Step 4:** Playwright (writes mocked): normal start body unchanged from today; trial start body includes `list_status:'trial', trial_limit:3`.

### Task 10: Trial cards, Decide now, decision popup

**Files:** Modify `index.html` — `loadShows` (`watching`/`allActive` filters ~6992-7000), `loadReading` (~8064), card markup, `bumpProgress`/`bumpChapter`/`setPage`, new modal markup + styles beside the existing finish modal (`openFinishModal`).

**Interfaces:**
- Consumes: `moveToList`, `putOnHold`, `trialLimit` from Task 8/9.
- Produces: `openTrialDecisionModal(kind, id): void`; `keepTrial(kind, id)` (status → `watching`/`reading`, `trial_limit` null); `rejectTrial(kind, id)` ("Not for me": confirm, then delete the row — my call, since it has no tracked history worth keeping).

- [ ] **Step 1:** Trial rows render in the Watching/Reading grids (included in `allActive`, never in Completed) with a "Trial 2/3" badge and a "Decide now" button. Progress count for the badge is episodes/chapters/pages watched.
- [ ] **Step 2:** In `bumpProgress`/`bumpChapter`/`setPage`, after a successful write, if the row is `trial` and new progress ≥ `trialLimit`, call `openTrialDecisionModal`. If `justFinished` fires at the same time, the finish modal wins and the trial converts via `keepTrial`.
- [ ] **Step 3:** Modal with the four exact options from Global Constraints. Drop → `moveToList` without confirm; Put on hold → `putOnHold`; closing (✕/Escape/backdrop) does nothing.
- [ ] **Step 4:** Playwright (writes mocked): step a trial 2/3 → 3/3, modal opens; dismiss, step again, modal re-opens; each option sends the expected PATCH/DELETE; Decide now at 1/3 opens it early.
- [ ] **Step 5:** Stats: trials counted in a "Trial" tile, not in Watching/Completed.

### Task 11: End-to-end pass and docs

- [ ] **Step 1:** Walk the full flow in Playwright with mocked writes on a Karl-scope show, a book, a manga, and confirm a Together-scope list renders no new buttons.
- [ ] **Step 2:** Append a dated entry to `docs/checkpoints.md`; add the migration note to `CLAUDE.md` ("Updating existing rows" section needs the new statuses: `trial`, `on_hold`, and `trial_limit`).
- [ ] **Step 3:** Stage for Karl's review; do not commit or push unless he asks.
