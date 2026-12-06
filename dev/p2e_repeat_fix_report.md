# p2e-repeat-fix: second solo session of the day (2026-12-06)

Branch `p2e-repeat-fix`, cut from the tip of `p2e-flare-split` (394b0a0). Not pushed.

## Step 0: the gates

### (a) Auto-open of the check-in sheet at the goal

| Gate | Set | Read | Key | Cleared |
|---|---|---|---|---|
| `AutoCheckIn._seen` (memory) + SharedPreferences `auto_checkin_seen_session` | `poke()` just before it opens the sheet (stored once the sheet showed); `sheetClosed()` when a sheet closes at or after the goal | `AutoCheckIn.due` | `'$uid|${session['started_at']}'` (the session's UTC start string, not a date) | Never. It is overwritten by the next seen key and loaded once per run. |
| `AutoCheckIn._key` / `_goal` / `_timer` | `arm()` on load, resume, and after every sheet | `due`, the goal timer | the same session key | `arm()` with no solo session |
| `AutoCheckIn._opening` | `poke()` | `poke()` | none | `whenComplete` of the open |
| **`DashboardPage._hasCheckedInToday`**, inside `_autoCheckInFree()` (the `canOpen` of AutoCheckIn) | `_markCheckedIn()` after a credited check-in (`teams_updated > 0`); every streak load, from today's check-ins (local day, `localTodayString`, user tz) | `_autoCheckInFree()` | the local day | Only by the next full load after the day changes (`_refreshIfNewDay` runs `_refreshIfStale`, and only while Home shows) |
| `_isLoading`, `_isCheckingIn`, `_crediting`, `_screenFreeForSheet()` (foreground, weekly plan, `WorkoutCelebration.isShowing`, `HeaderHold.active`, plan waiter, break dialog) | flows in flight | `_autoCheckInFree()` | none | when each flow ends |

### (b) The celebration card's flame, flare and sparks

| Gate | Set | Read | Key | Cleared |
|---|---|---|---|---|
| **`checkInAllTeams` pre-check `alreadyCheckedIn`** | any of my check-ins in `todayCheckIns` (local day) | `checkInAllTeams` | the local day | n/a (a fresh read each time) |
| `WorkoutCelebration._isShowing` (static) | `show()` | `show()` returns early while it is set | none | `_release()` on every dismiss path |
| `_flame` | `widget.buddy == null && streak > 0` | `_hero` | `result['streak']` | per card |
| `_moved` | `streak > streak_before` (server-confirmed) | the tick and the milestone only | per card | per card |
| `AnimatedCoachMax._running` | `animate && !reduce motion` | the clock (`streakFlameAt`) | none | per widget. Each card mounts a new Coach Max with its own clock from 0, and `streakFlameAt` flares at 2.4 s whether or not `previous` is set. |

There is no "play once per day" animation path and no persisted celebration flag. A grep of every `setString`/`setBool`/`setInt` in `lib/` finds only the auto-open key above.

### What explains each symptom

1. **No auto-open on the second and later sessions:** `_hasCheckedInToday`.
   - The first session's credit sets it, and it stays true for the rest of the local day.
   - Every later solo session then fails `canOpen`, so `poke()` returns silently at the goal (and on resume and on the minute tick), and the timer just shows complete.
   - Just after midnight it can also be stale-true from yesterday until Home reloads. `_refreshIfNewDay` only reloads while the tab shows.
   - The auto-open key is not the cause. It is keyed by the session's own UTC `started_at`, and a new session is a new row (finish and cancel delete the old one, and the sheet inserts a fresh `started_at`). So a new session was always eligible as far as AutoCheckIn was concerned.
2. **No flare on the later cards:** the `checkInAllTeams` pre-check.
   - A second session the same day returns `{'success': false, 'message': 'Already checked in today!'}` before reaching the server, with no `noop` flag.
   - So the dashboard shows no card and no message, and the sheet then just deletes the session row. With no card there is no flare.
   - The card itself is fine. Every card with a streak above 0 flares at 2.4 s, and the tick only depends on a server-confirmed rise (394b0a0).

### Ids, dates and the live data

- **Id reuse:** none. The session key is the UTC `started_at` string the sheet writes. The `id` is also new for each session, because the previous row is deleted by finish or cancel before the next insert.
- **Date keys:** `localTodayString()` and the server's `safe_user_tz` both use the user's zone. For Europe/Dublin in December, local time equals UTC, so local versus UTC made no difference here.
- **Live (read-only):** account 1dac27c6 (zone Europe/Dublin) has one check-in on 2026-12-05 at 00:30 UTC, one `daily_checkin` coin row, and no later credit that day. That matches later sessions that never reached the server.
- **Server:** live `finish_checkin_session` would answer a repeat finish with every team's `new_streak` and `updated: false`. Its credit is idempotent through the per-day unique key. The client never asks it, though, so this fix does not change that.

## Fix (client only, no migration, no DB change)

- **Auto-open gate:** `_autoCheckInFree` no longer checks `_hasCheckedInToday`. It now calls a pure top-level `autoCheckInFree(screenFree, loading, checkingIn, crediting)` in `lib/home/auto_checkin.dart`, so every solo session opens at its goal, including after a check-in earlier the same day or across midnight. `_hasCheckedInToday` itself is left alone. It still drives Home's checked-in state, the check-in button and the rest of the dashboard.
- **Guard key:** the key is now the session's own row id plus its start: `'$uid|${id}|${started_at}'`. A new session is always eligible, even one on the same start second.
- **Stale flag:** a new `AutoCheckIn.sessionEnded()` runs when the sheet returns finished (true) or cancelled (false), on both the resume path (`_showSessionSheet`) and the picker path. It keeps the ended session out of this run, since its row can outlive the credit for a moment, and it clears the kept key in SharedPreferences. A dismissed sheet (null) is unchanged: that session stays seen, including after a relaunch. It is not cleared on a "no session" read, because `getActiveSession` returns null on a network error too.
- **Repeat card:** a later session on a day already checked in now returns `repeatCheckInResult(streaks)` instead of `{'success': false, 'message': 'Already checked in today!'}`:
  - The result is `success: true`, `teams_updated: 0`, today's longest current streak and no `streak_before`.
  - The dashboard shows the card. The flame flares and sparks, with no tick, no achievement lookup, no `_markCheckedIn` and no partner bonus.
  - The server is still not called for a repeat, so no credit, coin or streak path changes. The sheet still deletes the session row, as before.
- **Flare:** the card's own flare code is unchanged. It already flared on every card with a streak above 0, and there was no per-day animation gate to remove. The only per-day gate on that path was the pre-check above.

## Tests

`test/repeat_session_test.dart` (9 tests):
- two solo sessions the same day, both auto-open at the goal;
- a new session id is eligible on the same start second;
- a session started before midnight and finished after still opens;
- dismissed, then relaunched: it does not reopen, a cancel clears the kept key, and a new session opens;
- the dashboard gate has no per-day check (source pin);
- three cards the same day: all three flare and spark, and only the confirmed rise ticks;
- a session from before midnight finished after: the card flares and ticks;
- Remove animations: the final number shows still, with no flare;
- `checkInAllTeams` no longer drops a repeat session (source pin).

**Before the fix:**
- The file did not compile against the old code, because `autoCheckInFree`, `sessionEnded` and `repeatCheckInResult` did not exist.
- With a temporary shim that put the old behaviour behind those names (per-day flag never cleared, old key, old "Already checked in" result), 8 of 9 tests failed.
- The one that passed is "a session from before midnight finished after: the card flares", because the card was already right.
- The shim was removed before the commit.

**After the fix:**
- All 9 pass.
- The old pin in `test/auto_checkin_test.dart` that required `!_hasCheckedInToday` in the gate now requires its absence.
- `flutter analyze` is clean, and `flutter test` passed 1160.

**Palette audit** (`dev/design/palette_audit.py` from p2e-e9):
- The three touched files gained no hits. Their counts are the existing debug-log emoji in services and Home's one existing white.
- The whole-`lib/` totals on this branch are 19 / 24 / 38 / 204, the same baseline as before e9, since this branch predates e9.

## Phone check (owner)

Two solo sessions the same day:
- the second auto-opens at its goal;
- both cards flare and spark;
- only the first ticks.

## Follow-up on p2e-stack-2: kill during the card (2026-12-06)

**Problem.** `sessionEnded()` cleared the kept "already opened" key as soon as the sheet closed. A later same-day session is finished on the client only, though, and its row was deleted by the sheet only after the credit call and the card (up to 8 s). A kill during the card left the row with no key, so the next launch auto-opened the finished session.

**Fix** (client only, no credit, coin or server change):
- **Client-only result:** `repeatCheckInResult` now carries `local_only: true`. Server results never do, so the first session of a day takes no new path.
- **Client-only finish:** on that result, the dashboard calls `_finishLocally` before `celebrateHomeCheckIn`.
  - It uses the resumed session, or reads it on the picker path.
  - `AutoCheckIn.finishedLocally` saves `done:<uid|id|started_at>` first, then deletes the row (`user_id` and `id`, own user only), all before the card.
  - The mark is cleared only after a delete succeeded. A failed delete keeps the mark and is retried once 2 s later in the background. If that also fails, the mark stays and the failure is logged.
  - The kill window is now the credit call plus that one read and delete, not the card.
- **Cold start:** `arm()` loads a kept `done:` mark. A session with that key never auto-opens; its orphan row is deleted quietly through `dropOrphan` (same retry), and the mark goes once that delete succeeded.
- **Server credit (first session of a day):** `sessionEnded()` now runs once `checkInAllTeams` returns success, when the server has deleted the row during the credit, rather than at sheet close. Nothing the user sees changes. A failed server credit leaves the kept key as it is, and the sheet's own fallback delete still runs after the card, as before.
- **Cancel:** unchanged. The sheet deletes the row and pops `false`, `sessionEnded()` clears the key, and the streaks reload. Only a cancel clears the key at sheet close now.
- **Overwrites:** a later seen key (an auto-open shown, or a sheet closed past its goal) replaces the mark. A delete that succeeds afterwards does not wipe that newer key.

**Tests** (`test/finish_orphan_test.dart`, 8 tests). On the current code, run through a temporary shim that put the old behaviour behind the new names (clear at once, then delete), 7 failed. The shim was removed before the commit.
- kill after the sheet closed, before the delete: no reopen on relaunch, and the orphan row is deleted (failed before: it reopened);
- delete fails: the mark is kept, one retry after the wait, no reopen (failed before: the key was cleared);
- delete succeeds: the mark stays while the delete is in flight and is cleared after it, and a new session is eligible (failed before: cleared before the delete);
- two solo sessions the same day still both auto-open. This is a regression guard: it passes on both the old and the new code, because the old code already did this;
- cancel still clears the flag, and only a cancel clears it at sheet close (failed before: a finish cleared it too);
- a repeat result is marked client-only (failed before);
- dashboard source pins: a finish no longer clears at sheet close, a cancel clears and reloads, the client-only row goes before the card, and the server path clears after its credit (failed before).

`flutter analyze` is clean, `flutter test` passed 1179, and the palette audit is unchanged at 0 / 23 / 38 / 202.
