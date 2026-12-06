# Check-in sheet redesign (2026-12-01)

Branch `p2e-checkin-redesign` from `p2e-palette`, local commits only. Approved boards: "Check-in sheet: ring plus Coach Max" (D1, left), "Check-in sheet: motion, live", "Check-in sheet: shadowy backgrounds" (option 1, Soft ripples).

## Step 0 answers

**a) Streak.** The old sheet had no streak at all. The dashboard holds every team (`_allStreaks`), today's check-ins per team (`TeamStreak.todayCheckIns`), buddy breaks (`_buddyOnBreakToday`) and `_hasCheckedInToday`; it now computes the two numbers with `checkInStreakPreview` (`lib/services/team_streak_service.dart`) and passes them to the sheet. "Now" is the highest current streak across teams. "At the goal" is the highest of each team's projected value, where a team goes up by one only when the server's AND-gate in `_recompute_team_streak` would close the day:
- I have not checked in today,
- every other human member has a check-in or an uncancelled break today (Coach Max never counts, so a Coach Max team moves on my check-in alone),
- and the last complete day was yesterday, or the streak is 0 (it then starts at 1).

Anything else counts as unchanged. Checked against the code paths: the user's check-in goes through `_credit_checkin`, which first cancels the user's own break for that day ("working out cancels today's break"), inserts the check-in and runs `_recompute_team_streak`. On a Coach Max team that alone closes the day, and the bot's later `_finish_coach_max_checkin` just gets `already_today`. Two known limits, neither of which shows a +1 the server will not give:
- A gap fully covered by break days is valid on the server (+1) but shows unchanged here, because the client does not hold every member's break history.
- A streak that is already broken but not yet reset by the hourly `reconcile_stale_streaks` still shows its old number (the dashboard shows the same number) until the job runs.

**b) Coins.** Not knowable on the client. `_apply_checkin_rewards` pays 10 base plus 5 co-op per team only if a partner already checked in, adds milestone coins at 7/30/100 under their own 300 cap, and clamps everything to a 100-coin daily cap counted from the server's transaction history for that credit day, across all teams. The tile shows the toll icon with "Coins" over "on finish" and no number. There is also no post-finish state in the sheet: `_completeCheckIn` pops the sheet before `onCheckInComplete` runs, so the real number never reaches it (the dashboard's confirmation is where results show).

*Update 2026-12-01:* the tile now shows the server's own number before Finish, from the read-only `preview_checkin_coins` (migration `20261201120000`, not applied yet; see `p3_2e_coin_preview.md`). Until it is applied the tile keeps the plain "Coins" over "on finish".

**c) Goal.** Same field and rule as before, unchanged: `checkInGoalMinutes(plannedDuration) = max(plannedDuration ?? 30, 15)` and reached when `elapsed.inMinutes >= goal`. The caption uses the real goal minutes.

## Tokens

Added one: `shadowSoft24` (black at 24 %), the ripple shadow band, in `AppColors` (field, default, `copyWith`, `lerp`) and pinned in `test/shadow_tokens_test.dart`. Its value comes from the constructor default, so all three skins get the same value, as with the other shadow tokens. Everything else is an existing token: `cardBackground`, `claySurface`, `claySurfaceLight`, `subtleText`, `colorScheme.onSurface`, `warn`, `success`, `streakOrange`, `readableForeground`, `shadowSoft30`, `colorScheme.primary` (spark accent). Alphas (glint 11 % / 14 %, glow 55 %) are `withValues` on tokens. The raw-hex list in CLAUDE.md is unchanged; the new files hold no hex and no `Colors.*` (the one `Colors.transparent` is the modal background in the untouched `show()`).

Contrast on Emerald Ink, computed with `AppColors.contrastRatio`: onSurface on claySurface 8.01, subtleText on claySurface 5.93, onSurface on cardBackground 11.29, subtleText on cardBackground 8.35 (9.65 under a shadow band), Finish ink on streakOrange 4.98 (dark ink).

## Where it differs from the mockup, and why

1. **Cancel Workout stays**, as a subtleText text button under the footer. The layout list leaves it out, but it is the only way to abandon or leave a session.
2. **Footer wording** is today's: "Timer runs in background. Close this and continue using the app!" (the spec says keep it when it differs).
3. **Coin tile** never shows a number (answer b), so at the goal it only pops; there is no value to cross-fade to.
4. **Ring fill at the goal moment.** Progress uses the same rule as the goal, so the ring is already at 100 % when the moment fires; only the colour shift, pulse and sparks are visible.
5. **One controller for the goal moment** (1.4 s) with intervals for its parts (colour 600 ms, hop 350 ms, tile pop 250 ms, pulse and sparks), instead of one per part. "Opened past the goal" is then just value 1. Seven controllers in all: open, colon, float, goal, glow, flame, breathe; all disposed.
6. **Reduced motion and Coach Max.** The sheet's float keeps running, but `AnimatedCoachMax` stops its own face animation under remove-animations (the same as on the dashboard), so the face is still. The line swap still animates (it is not in the reduced list).
7. **Mockup hex** 143A30 / 215D4E is not used; the computed `claySurface` / `claySurfaceLight` tokens are.
8. **Sheet shape**: full width (the old sheet has no side margins), top corners 24.
9. **Finish before the goal**: same enable rule as before; it shows the flag and "Finish workout" at 50 % opacity (the old lock icon and "Complete Goal to Check In" label are gone).
10. **No AI badge** on Coach Max: the mockup shows none, though other Coach Max avatars carry `AiCornerBadge`. Owner question below.
11. **Bubble text** is two lines at most with an ellipsis. The bubble is a fixed 62 px by spec, so at large system text sizes the second line is clipped rather than growing.
12. **Timer** scales down inside the ring for very long sessions (it would otherwise overflow past three-digit minutes).
13. **Coach Max float** travels 0 to 3 px up. The hop adds 14 px and a 1.06 scale on top.
14. **Header glow** skipped (it is not free).
15. `workoutEmoji` is still written to the session row (resume needs it) but is no longer drawn.
16. `workoutTypeIcon` was private to the history sheet; it is now a top-level function there, and both sheets call it.

## Performance notes (not measured on device)

No frame timing was taken: that needs a profile build on the phone, which is the owner's install. By construction:
- The second tick sets a `ValueNotifier`; only the digits (in their own `RepaintBoundary`) rebuild, and the ring repaints in its own boundary. A widget test checks that the rest of the sheet keeps the same widget instances across a tick.
- The ripple blur is recorded once into two textures (shadow bands, white glint mask) with `Picture.toImageSync` at min(device ratio, 2), sized to the sheet. Breathing redraws those two textures under a scale each frame; the glint colour comes from a colour filter, so the warn-to-success cross-fade needs no third image. The textures are rebuilt only if the sheet size, ring centre or shadow colour changes.
- Sparks and pulse are one painter in a `RepaintBoundary`, built only after the goal and only with animations on.

If the 7a shows jank, name the moment (opening, breathing, goal moment); `dumpsys gfxinfo` on the release build gives frame times without a debug install.

## Tests

1033 to 1053, all green, `flutter analyze` clean.
- Changed: `test/checkin_sheet_messages_test.dart` (imports the now-public line lists instead of regex-parsing `(Icons.x, '...')` entries; adds a no-duplicate check), `test/shadow_tokens_test.dart` (pins `shadowSoft24`).
- New: `test/checkin_sheet_view_test.dart` (7: in progress, opened past the goal, Finish ink and fill, goal moment while open, reduced motion builds no burst/pulse/glow, a tick rebuilds only the timer, lines follow the faked session clock), `test/coach_line_rotation_test.dart` (6: 7-minute constant, no back-to-back repeat over 20 rotations before and after the goal, boundary, pool switch at the goal, post-goal count from the goal, same time gives same line), `test/checkin_streak_preview_test.dart` (7).

## Commits

1. `a81ef3a` Add the shadowSoft24 token and the check-in sheet ripple background
2. `5ad0c6e` Split the check-in sheet into session and view, with the Coach Max row and workout label
3. `f4b0205` Add the progress ring, streak and coin tiles and the Finish button to the check-in sheet
4. `bbd3f8a` Add the check-in sheet motion, goal moment, ripple background and reduced-motion rules
5. `8ab5d7f` Rotate Coach Max check-in lines every 7 minutes of session time
6. `d0bc6ac` Test the check-in sheet states, goal moment, reduced motion, line rotation and streak preview
7. `f88222b` Add the check-in sheet redesign report and mark the audit item done
8. (this commit) Finish button semantics, ripple re-centring on rotation or text size, report corrections

## Build and install (owner)

```bash
flutter build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=build/symbols
```
```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

`build/symbols` was overwritten by this build. If an earlier shipped build's symbols live only there, they are gone; per `dev/release_build.md` they should already be archived elsewhere. This APK is a test build, not one to ship.

## Owner eyeball list (Emerald Ink, Pixel 7a)

1. Open the sheet with a fresh workout: the ring draws in, the timer fades in, the colon blinks, Coach Max floats, the ripples breathe.
2. Reopen during a session past the goal: goal state at once, no burst.
3. Stay open across the goal minute: colour shift, pulse, sparks, hop, tile pop, Finish glow starts.
4. Lock the phone for several minutes with the sheet open, then unlock: the ripples still draw (cached textures) and the timer catches up.
5. Settings, Accessibility, Remove animations on: no ring draw-in, pulse, sparks, glow, flame or colon blink, and the ripples are still. Coach Max floats; his face is still, as on the dashboard.
6. Rotate the phone with the sheet open: the ripples stay centred on the ring.

## Owner questions

1. Should Coach Max carry the `AiCornerBadge` here, like his other avatars?
2. Is the conservative streak rule right, showing no +1 across a break-covered gap?
3. Is Finish at 50 % opacity the right locked look before the goal?
