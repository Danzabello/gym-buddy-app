# p2e-finish-pulse: Finish draws attention at the goal (2026-12-06)

Branch `p2e-finish-pulse`, cut from the tip of `p2e-stack-2` (3ab67ea). Not pushed. Mockup: P2 `Checkin_Motion` board ("Finish button: at the goal it starts a slow orange glow pulse"), with the prompt's refinements: three pulses then steady, once per open, and an outline plus label under Remove animations.

## Step 0: where things were

All in `lib/widgets/workout_checkin_sheet.dart`:
- **Goal state:** `_CheckInSheetViewState._absorb()` sets `_reached` once `elapsed.inMinutes >= goalMinutes`. The first known time is the opening state, so a sheet opened past the goal shows the goal state with no goal moment. The ring caption swaps to `goal reached` in `_ring()`, under the timer digits (a `ValueListenableBuilder` on `elapsed`).
- **Ring flash:** `_BurstPainter` drew the flash ring and the ten sparks from the 1.4 s `_goal` controller. It played only when the goal was reached while the sheet was open; on an open past the goal `_goal` is set to 1, so nothing flashed.
- **Finish:** the private `_FinishButton`, used once in the sheet's column. At the goal it had a `_glow` controller that looped forever (1.8 s box-shadow spread).
- **Remove animations:** the sheet reads `MediaQuery.disableAnimationsOf(context)` into `_reduce`, the switch the rest of the app reads.

## What changed

- **Pulse:** `_glow` is replaced by `_pulse`, a one-shot 2.5 s controller (`kFinishPulse`).
  - `finishGlowAt(v)` gives three glows in the first 85 %. Each spreads 10 px past the button while it fades from 55 %, eased out.
  - It then fades in a faint halo, 3 px at 30 % (`kFinishRestOpacity`), that holds until Finish is tapped. "Then steady" was read as a steady halo. Setting `kFinishRestOpacity` to 0 removes it.
- **Glow layer:** a CTA-token (`streakOrange`) rounded rect, blur 4, behind the button in a `Stack` (`Clip.none`, `IgnorePointer`). Only its opacity and scale animate. The button, its text, size and tap area are untouched, and the Stack is built the same way in every state, so the button never remounts mid-press.
- **When it plays:**
  - goal reached while the sheet shows: at once;
  - opened past the goal, including the auto-open: when the 600 ms ring draw-in ends, so the flash lands on a drawn ring and not on the sheet while it slides up.
- **Once per open:** a `_pulsed` flag in the sheet's state. A tap on Finish stops it and clears the halo; dismissing disposes the controller.
- **Ring flash:** the flash ring now runs on the first 840 ms of `_pulse`, the same timing it had on `_goal`. It flashes once in all three cases. The sparks stay on `_goal`, so they still play only for a goal reached while the sheet is open.
- **Remove animations:**
  - nothing starts: the pulse jumps to its end, the glow layer is not built, and there is no flash;
  - Finish gets a 2 px `streakOrange` outline 5 px outside its edge, with a small "Goal reached" label above it (12 w800, `success`, not the warm CTA token).
  - Turning the switch on mid-pulse snaps it to the end, and turning it off again does not replay it.
- **Coach Max line swap:** its 250 ms swap ignored Remove animations, unlike the streak tile beside it. It now uses `Duration.zero` under reduced motion, so nothing at all runs at the goal with the switch on.

## Checks

`test/finish_pulse_test.dart` (10 tests):
- the curve has three glows, then the halo;
- opened past the goal: the pulse and the ring flash start;
- before the goal, nothing starts; at the goal, both start;
- three pulses while open, then steady; later ticks never replay; a new open plays again;
- a tap stops the pulse, clears the halo, and the button rect does not move;
- a tap during the 600 ms ring draw-in: the pulse never starts (this test fails if `_stopPulse` does not set the once flag);
- Remove animations turned on mid-pulse shows the outline and label; turned off again it shows the steady halo with no replay;
- Remove animations at the goal: outline and label, no glow and no flash, no new frame callback;
- Remove animations opened past the goal: the same;
- at 3x text, the glow's full reach stays inside the sheet, and the sheet's own edge is the only clip above it.

`flutter analyze` is clean, `flutter test` passed 1189, and the palette audit is unchanged at 0 / 23 / 38 / 202.

## Found, not changed

The sheet has no scroll view. At 2x text and above it overflows its column on every phone size tried (320 x 568, 360 x 780, 412 x 915), and at 1.3x on 320 x 568. The committed code (3ab67ea) overflows in exactly the same cases, so this change did not cause it. The reduced-motion label adds 24 px but creates no new overflow case.

## Phone check (owner)

- Open a session past its goal: the ring draws in, flashes once, Finish glows three times, then a faint halo stays.
- Reach the goal with the sheet open: the burst and sparks, then the same three glows.
- Tap Finish mid-pulse: the glow stops at once.
- Remove animations on: no movement; an orange outline and "Goal reached" above Finish.
