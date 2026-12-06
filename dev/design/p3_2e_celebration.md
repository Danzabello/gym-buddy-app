# Workout celebration redesign (2026-12-01)

Branch `p2e-celebration` from `p2e-checkin-redesign`, local commits only. Approved boards: "3.2e celebration overlay" (final), "3.2e celebration: Coach Max ideas" (idea 3, Speaker party), "Check-in sheet: the AI note" (option C). File: `lib/widgets/workout_celebration.dart`.

## Commits

1. Skipped: the ripple backdrop was already shared (`lib/widgets/checkin_ripples.dart`).
2. `3f3c724` card, tiers, copy and the AI note.
3. `524ae4d` `speakerPulse` on `AnimatedCoachMax`, sway, sound arcs and equaliser.
4. `ddb4c85` one 8.3 s timeline, `kCelebrationStay` (8 s), drain bar, exit fade, per-overlay cancellable timer.
5. `295d120` tests.
6. `4041fa8` Continue announced as a button; teardown-without-hide test.
7. This record and the reduced-motion test (see the decision below).

## Step 0 answers

**a) Callers.** `show()` is called only from `FinishHooks.live` in `lib/pages/finish_flow.dart`, through `finishWorkout`. From `workout_page.dart`: `type` is the workout type (default `'Workout'`), `minutes` is the time since `workout_started_at`, `buddyName` is the other person's `display_name` or null. `schedule_page.dart` passes `completed: true`, so it never celebrates. The check-in sheet does not call it on this branch.

**b) Ripples.** `CheckInRipples` was already its own widget. The card reuses it with the sheet's shadow token (`shadowSoft24`) and a still success glint at 14 %, centred on Coach Max (26 + 65 px from the card top). No breathing.

**c) Coach Max under reduced motion.** `AnimatedCoachMax` stops its own ticker under `disableAnimations` on every branch, so the dashboard's Coach Max is still with remove-animations on (its code comment and `p3_2e_checkin_redesign.md` say the same). The spec's premise, that the dashboard keeps him animating, was wrong: there was no mechanism to reuse.

**Decision (owner, 2026-12-01): keep him still.** Under remove-animations the card shows Coach Max in his still happy pose, with no ticker, no sway, no ear pulse, no arcs and no equaliser, matching the dashboard and the check-in sheet. No opt-in parameter was added and `AnimatedCoachMax`'s reduced-motion handling is unchanged. Pinned by the test "reduced motion keeps Coach Max still: happy pose, no ticker, no sway or pulse".

**d) Timer and lifecycle.**
- The old 4 s `Future.delayed(hide)` could hide a later overlay. Each overlay now owns a `Timer`, cancelled in `hide()`; a tap or the timer dismisses only its own overlay.
- An overlay torn down without `hide()` used to leave `isShowing` true and `finishWorkout` waiting forever. It now releases both (tested).
- The 200 ms confetti delay is a cancellable timer.
- `isShowing` turns false at `hide()` while the card still plays its 400 ms exit. The header gate's 300 ms confirm can start the header motion during the last 100 ms of that fade.
- `HeaderHold` expires at 20 s; the 8 s stay fits inside it. Neither is changed.

**e) AI note.** `kCoachMaxAiNote` lives in `lib/widgets/workout_checkin_sheet.dart`; the card imports it.

## Added

No tokens. One parameter: `speakerPulse` on `AnimatedCoachMax` (default false). Also `kCelebrationStay` and the public `celebrationTier()`. Accent is `colorScheme.primary`, as for the sheet's sparks. `claySurfaceLight` measures `#215D4E` in Emerald Ink, matching the board.

## Readings where the spec was open

- The sway runs 0.6 s each way: one full sway is 1.2 s.
- Equaliser bars grow up from the bottom and go up and down once in 0.7 s.
- The pop is 0 to 1.18 to 1 in two eased steps (a single easeOutBack overshoots only to about 1.1).
- The drain bar empties from the left. Dismissal is at 8.0 s; the bar ends at 8.3 s, under the exit fade.
- Card and button shadows both use `shadowSoft30`.
- The buddy avatar is a person icon: the overlay receives only a name.
- A null name hides the buddy line; a blank name says "your buddy". `workout_page.dart` gives null in both cases, so "your buddy" cannot appear today.
- Under reduced motion the equaliser's space is kept, so the layout does not shift, and the exit fades without the scale.

## Large text

Measured with the test font, whose square glyphs are wider than Roboto, so these are the worst case:

| Screen | 1.0x | 1.3x | 2.0x |
|---|---|---|---|
| 360x780 | fits, note 13 px above the drain bar | overflows by 103 px | overflows by 594 px |
| 412x915 | fits | fits, note 13 px above the drain bar | overflows by 226 px |

Where the card overflows, the bottom (Continue and the AI note) is cut off. Layout unchanged by instruction; the owner decides after seeing it on the phone. Only the 412x915 at 1.3x case is a committed test.

## Not done

No build installed and no frame times measured on the phone.

```bash
flutter build apk --release --obfuscate --split-debug-info=build/symbols --target-platform android-arm64
```
```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```
