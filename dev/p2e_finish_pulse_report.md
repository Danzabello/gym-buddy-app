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

## Follow-up: the sheet scrolls at large text (2026-12-06)

### Step 0

The sheet is `CheckInSheetView`: a clipped `Container` (radius 24) over a `Stack` holding the ripples layer and a `SafeArea` > `Padding(18, 12, 18, 18)` > `Column`. The column holds, in order:
- the handle (4 px);
- the Coach Max row, a fixed 62 px with the speech bubble at 62 px;
- the workout label;
- the ring (a fixed 176 px square, with the digits and caption inside);
- the two tiles;
- the reduced-motion label;
- Finish (a fixed 54 px);
- the timer note, Cancel, the divider and the AI note.

Nothing scrolled. It is shown with `showModalBottomSheet(isScrollControlled: true)`, so its height is capped at the screen.

Where the bottom gets cut off (the AI note's bottom past the screen edge, and a column overflow), on the old sheet (52ff04d). Two fonts were measured:
- **Roboto:** the Android default. The app bundles no font, so this was loaded from the Flutter SDK.
- **Test font:** the widget-test font, whose glyphs are a full em wide. It is a worst case.

| Text | 320 x 568, Roboto | 412 x 915, Roboto | 320 x 568, test font | 412 x 915, test font |
|---|---|---|---|---|
| 1x | cut, 28 px | fits | cut, 60 px | fits |
| 1.15x | cut, 45 px | fits | cut, 100 px | fits |
| 1.5x | cut, 82 px | fits | cut, 196 px | fits |
| 2x | cut, 164 px | fits | cut, 352 px | fits |
| 3x | cut, 488 px | fits | cut, 774 px | cut, 284 px |

So in Roboto, a small phone already loses 28 px at 1x, and a normal phone fits even at 3x. The normal phone fit at 3x only because the Coach Max line was silently clipped.

With the new sheet in Roboto, nothing overflows at any of these scales. It scrolls on 320 x 568 at every scale (28 px at 1x). On 412 x 915 it scrolls only at 3x, by 73 px, because the bubble now grows to show its whole line.

There were three more overflows inside the sheet (test font; in Roboto only at 3x on 320 x 568):
- **Finish label:** "Finish workout" overflowed the button from 1.3x (320) and 2x (412).
- **Coach Max bubble:** it overflowed its fixed 62 px from 2x. Its line was also clipped silently, without an error, from about 1.15x.
- **Ring centre:** the digits and caption overflowed the 176 px ring by 9 px at 3x.

### What changed

- **Handle:** it stays outside the scroll area, so dragging it still closes the sheet when the rest scrolls.
- **Scroll area:** everything below the handle is in a `SingleChildScrollView` inside a loose `Flexible`. When the content fits, it is exactly as tall as the content and cannot be dragged, which is the old layout. Otherwise it fills the sheet and scrolls.
- **Finish stays in view:** when its own place is out of view, it is shifted by a translate onto the nearer edge of the scroll area, `kFinishEdge` (18 px) inside it, which is more than the glow's 14 px reach.
  - While held, a band of `cardBackground` sits behind it, under the glow, with a short fade on the open side. Content scrolls away beneath it.
  - It returns to its own place as that place scrolls into view.
- **Footer:** Finish and its footer (the timer note, Cancel and the AI note) are one stack with Finish painted last. When the footer is taller than the scroll area (3x on 320 x 568 in the test font: 782 px against 538 px), Finish is held at the top edge and the footer scrolls under it.
  - The stack hit-tests its children outside its own box, so a shifted Finish takes taps.
  - Screen readers still read in place: Finish, Cancel, then the AI note last.
- **Coach Max bubble:** `max(62, padding + label + two lines at the text scale)`, which is exactly 62 at 1x. The "COACH MAX" label scales down if it is too wide.
- **Ring centre:** the digits and caption scale down, only when taller than the 176 px ring.
- **Finish label:** scales down to fit the button. The button stays 54 px.
- **Unchanged:** copy, colours, the open and close animation, the pulse, and the Remove animations look.

### At 1x

- **Normal phone:** with Finish held in place, nothing changes. Three goldens recorded from the old code (52ff04d) still match pixel for pixel: in progress, goal, and goal with Remove animations. The goldens use the test font; the real font gets the same constraints at 1x, so it lays out the same.
- **Paint order:** Finish now paints above its footer. During a pulse the glow's outer edge, the last 4 px of its 14 px reach, can tint the top of the timer note's line box. Before, the note drew over the glow.
- **320 x 568 at 1x:** the sheet now scrolls by 28 px in Roboto (60 px in the test font) instead of cutting that much off. Finish stays in its own place there.

### Checks

`test/checkin_sheet_scroll_test.dart`:
- the three 1x goldens;
- at 1x nothing can scroll, and there is no band;
- at 2x and 3x on 320 x 568 and 412 x 915, each case checks:
  - no overflow error;
  - Finish is on screen, at least 18 px inside the scroll area;
  - Finish is tappable;
  - scrolled to the end, the AI note shows and Finish is still on screen;
  - Cancel can be scrolled into view clear of Finish and tapped;
  - back at the top, Finish is still on screen;
- held at the bottom edge: the band shows and Finish sits 18 px from the edge;
- held at the top edge over its footer (3x on 320 x 568, scrolled to the end): the band shows, and a tap lands on Finish, not on the footer under it;
- every size case also taps Finish at the end of the scroll. Without the stack's loose hit test, the held-at-the-bottom tap fails.
- at 3x, the glow's reach stays inside the scroll area and the sheet: held, part-scrolled and at the end.

Two older checks were rewritten to test what they mean:
- **AI note:** it is last in screen-reader traversal order, and nothing above it has an opacity below 1. The scroll view's overscroll stretch is a transform, not a fade.
- **Glow at 3x:** it stays inside the scroll area. The scroll view adds its own edge clip, so "one clip only" no longer held.

`flutter analyze` is clean, `flutter test` passed 1201, and the palette audit is unchanged at 0 / 23 / 38 / 202.

### Phone check (owner)

- **Largest text size:** the sheet scrolls, Finish stays on screen with the band behind it, and the pulse is not cut.
- **Handle:** dragging it closes the sheet.
- **Normal text on a normal phone:** looks exactly as before.
