# Workout celebration, buddy variant (2026-12-01)

Branch `p2e-celebration-buddy` from `p2e-celebration` (all six celebration commits present), local commits only. Approved board: "Buddy celebration: flame badge, each player's colour" (`Celebration_Final`, Gym Buddy P2 mockups). The solo card is unchanged.

## Commits

1. `f57c83e` `AvatarRig` interface and registry (`lib/widgets/avatars/avatar_rig.dart`); the bear and Coach Max painters take an optional pose.
2. `80c49a3` `StreakBadge.flame`: flame shape, breathing core, 250 ms pop, no-number mode. The circle badge is unchanged.
3. `d1bf9f4` Buddy hero and choreography in `workout_celebration.dart`.
4. `8d20dc9` Plumbing: `workout_page.dart` to `finishWorkout` to `show()`, the pair streak in `ScheduleDeps`.
5. Skipped: the old popup was already gone (Step 0 b).
6. `0f5cac0` Tests.
7. `e029e23` This record.
8. A test that `WorkoutPage` hands the celebration the card's data for a ready buddy and nothing for one who is not ready; the shared streak read is now dropped once it lands; this record updated.

## Tests

`flutter analyze`: no issues. `flutter test`: 1097 passed, 0 failed (1085 before this branch, plus 10 in `workout_celebration_test.dart` and 2 in `schedule_pages_test.dart`). The solo celebration tests are unchanged and pass.

Release build: `flutter build apk --release --obfuscate --split-debug-info=build/symbols --target-platform android-arm64` built `build/app/outputs/flutter-apk/app-release.apk` (29.0 MB) from the final app code (`76c1388`). Archive `build/symbols` outside the repo if this build ships (`dev/release_build.md`).

## Step 0 answers

**a) Values at finish time.** All of them are read in `WorkoutPage._onAction` (Finish) and passed as call arguments, so a realtime refresh during the finish cannot change them.

| Value | Source at that moment |
|---|---|
| Buddy avatar id | card JSON `other_person.avatar_id` (`otherPerson(_w).avatarId`) |
| Buddy ring colour | card JSON `other_person.ring_color`, which `_workout_card_json` computes from the buddy's equipped `ring_color` shop item. It is the same data the workout card's split ring draws. |
| My avatar id, my ring colour | `_me`, loaded at page open by `ScheduleDeps.loadMe` (`user_profiles.avatar_id`, `CoinService.getEquippedColorHexForUsers`). If it has not loaded, my side gets the fallback border. |
| Streak after | `finish_checkin_session` returns `teams[]` with `streak_id`, `updated` and `new_streak`, matched by the pair's `streak_id`. |
| Streak before | Not in the finish result (no previous value, no members). `_streak` on the page is the highest streak across all teams, not this pair's. Smallest fix: `ScheduleDeps.loadPairStreaks`, read at page open from the same `getAllUserStreaks` call `loadStreak` already makes. The two loaders share one request, which is dropped once it lands. The map is buddy id to `(streakId, streak)`, leaving out Coach Max teams and teams that are not exactly two members (`get_user_streaks` lists every member, the caller included). |

The count ticks only when the finish result says the team was `updated` and the new count is higher than the one read at open. A reset (new count lower) never ticks down. If the pair map is missing, or no team in the result matches, the number is hidden. No RPC or migration was touched.

I read the "before" value at page open rather than just before the finish, so the credit path gets no extra round trip and no new failure point. The buddy cannot finish first without closing my page, and a check-in elsewhere today makes `updated` false, which means no tick. If the server recomputes the streak by more than one step (a late credit filling a gap), the tick shows that real jump, for example 12 to 14; it never shows a fall.

**b) The old popup.** `BuddyCompletedWorkoutPopup` (`lib/widgets/join_workout_popup.dart`) was deleted in `b1629ba` ("Workout Schedule: one server-driven card..."), an ancestor of this branch. There is no file and no call site left, so nothing was removed here. For the record, `complete_workout` closes the shared workout row for both people. The second person's page then shows `closed` ("This workout is over."), so only the first finisher reaches the celebration. The waiting state (I finished, my buddy has not) is not built.

**c) One rig for both.** Neither widget could be driven as it stood: in the happy mood each hops, flaps and chatters forever on its own 0.9 s clock. The smallest change is an optional `RigPose` (ear 0 to 1, mouth squash 0 to 1, tilt in radians, clock) on the two private painters. With a pose, the painter skips its own hop and breath, and ears, mouth and tilt come from the pose. Geometry and drawing are unchanged. `BearRig` and `CoachMaxRig` sit beside their painters (the frame tint is illustration hex, so it stays under `avatars/`). Each gives `hop(p)` (its own 0.3/0.6 keyframes, normalised), `hopSeconds` (0.9) and `painter(mood, pose)`. `rigFor(id)` maps `'coach_max'` to Coach Max and everything else, null included, to the bear. No wolf. `AnimatedBear` and `AnimatedCoachMax` themselves are unchanged, including their reduced-motion handling.

**d) Buddy workout, defined in code.** `buddyWorkoutPartner(w)` in `finish_flow.dart` returns the partner's id when all of these hold:
- `other_person` is present,
- its id is not `CoachMaxService.coachMaxId`,
- the other side's ready flag (`buddy_ready` when I created the workout, else `creator_ready`) is true,
- the other side's cancelled flag is false.

This is the test `finish_checkin_session` uses (M6a) to credit the partner with this finish, so the shared streak moves for both. A buddy who never readied, or who left mid-workout, gets the solo card. `show()` also maps a `CelebrationBuddy` whose id is Coach Max to the solo card. The buddy variant is triggered only by the new `buddy:` object, never by `buddyName`.

**e) Height.** The solo hero is already 168 px in code (Coach Max 130, gap 6, equaliser 32), not 150. So the buddy hero (168) adds nothing, and the buddy card is shorter because it has no AI note and a shorter buddy line. Below 288 px of content width the hero scales down (FittedBox): 0.889 at 360 wide, where it is 256x149.

## Large text

Same method and inputs as the solo record (test font, "Upper Body", 95 min, a buddy). The solo rows reproduce the solo record exactly. The gap is from the last element (Continue on the buddy card, the AI note on the solo card) to the drain bar.

| Screen | Scale | Solo card | Buddy card |
|---|---|---|---|
| 360x780 | 1.0x | 670 px, 13 px gap | 562 px, 27 px gap |
| 360x780 | 1.3x | overflows by 103 px | 691 px, 23 px gap |
| 360x780 | 2.0x | overflows by 594 px | overflows by 420 px |
| 412x915 | 1.0x | 596 px, 13 px gap | 541 px, 27 px gap |
| 412x915 | 1.3x | 795 px, 13 px gap | 686 px, 23 px gap |
| 412x915 | 2.0x | overflows by 226 px | overflows by 71 px |

The buddy card fits at 1.3x on both screens. At 2.0x it still cuts off the bottom, as the solo card does; layout was left alone, as for solo. Committed test: 412x915 at 1.3x, Continue clears the drain bar.

## Built

- Frames are 104 px circles with a 3 px border in the player's ring colour and a glow at 35 % alpha, blur 14. The fill is the rig's tint (bear: fur `A9733A` at 22 %, as on the board). The art is 90 px, and the buddy's is mirrored. `frameColour(Person)` in `finish_flow.dart` is the one lookup; switching to the avatar border colour is a one-line change there. A null colour gives a `claySurfaceLight` border and no glow.
- Flame badge, 64 px wide, top-aligned and centred between the frames (board positions: hero 288x168, frames at top 42 with 20 px insets, badge at x 112). It does not reach the faces. The outer fill is a vertical gradient from the tier colour (lightness +0.10 at the top, -0.12 at the bottom). The stroke is 2.2 with round joins, and the glow is the tier colour at 65 %, radius 8. The core is the same path at 0.62, anchored at (15, 35), with a lighter gradient (lightness 0.85 to 0.77 of the tier hue), breathing 1.07 by 1.1 from the bottom every 0.9 s. The count is 23 px, weight 900, tabular, in `readableForeground` of the core, and scales down with FittedBox at large text.
- Count: the previous value, then at 1.6 s a 250 ms cross-fade to the new one with a pop of 1 to 1.18 to 1 in 250 ms (StreakBadge's own tick timer and pop controller). Equal counts, or an unknown previous count: no tick. On 7, 30 and 100, when the count ticks onto them, StreakBadge's existing burst rings and confetti play. Missing data: no number (semantics "Streak").
- Choreography, all from the card's existing 8.3 s timeline (no new controllers):
  - 0 to 0.6 s: card in.
  - 0.6 to 1.2 s: players scale 0.6 to 1 and fade in, sliding 24 px toward the centre.
  - 1.0 to 1.6 s: badge fades in, scales 0.4 to 1 and rises 12 px; the core breathes from 1.0 s.
  - 1.6 s: count ticks. Both heads tilt 6 degrees toward the badge (0.3 s). Each frame hops 10 px on its rig's hop curve (0.9 s), with ears and mouth going once with it. Ten sparks burst from the point where the frames meet (1.6 to 2.6 s).
  - Then idle until dismissal: a 3 px bob every 2.4 s, an ear flap every 3 s (the buddy's half a beat later), and the core keeps breathing.
- Headline, subtitle, chips, Continue, stay and drain bar are as on the solo card. Buddy line: "You and your buddy kept the streak going." No AI note. The ripples centre where the frames meet. The overlay's timer, `isShowing`, the header gate and teardown are unchanged.
- With no streak data the flame takes the 0-day tier colour (Spark, `streakOrange`), because the tier comes from the count.
- On 7, 30 and 100 the existing milestone pop (1.6x for 1.4 s) briefly covers the inner edge of both frames, faces included, before settling.
- A three-digit count (100 and up) is scaled down by the FittedBox to fit the core, so it reads smaller than two digits.
- Reduced motion: the card only fades in. Static happy pose with the 6 degree tilt, final count at once, no breathing, hop, flap, sparks or confetti. The drain bar stays. The heads are painted once (tested: the same painter object across frames).

## Where it differs from the board, and why

- Tilt 6 degrees (board 9): the prompt.
- One hop at 1.6 s, then idle (board loops the hop every 0.9 s): the prompt says it plays once.
- The hop moves the whole frame 10 px on the rig's curve. The board hops the head inside the frame by 14 of 240 units, with squash and stretch. The rig hook is the hop curve, so the scene moves the frame.
- The tilt turns the head inside the frame about its chin; the board turns the frame about its bottom. The frame is a circle, so the visible result is the same, but the border and glow stay level.
- Pop 1 to 1.18 to 1 in 250 ms (board 1 to 1.28 to 0.96 to 1 over about 0.5 s, which is the circle badge's existing pop): the prompt.
- Count weight 900 with a cross-fade (board 800 with a 14 px slide): the prompt.
- Count tick at 1.6 s (board about 2.2 s): the prompt.
- Players slide 24 px (board 170 px with an overshoot): the prompt says a slight slide. The badge also rises 12 px as it scales in (board: scale only), because the prompt says it rises.
- Flame stroke: the board's white is `colorScheme.onSurface` (cream `F8E7C9` in Emerald Ink). No white token exists, and new widget code may not use `Colors.*`. Owner's call whether to add a token.
- Gradients are derived from the tier colour by HSL lightness instead of the board's fixed `FCCD54`/`C4951C` and `FFF3B0`/`FDE68A`. For the Ember tier (`warn`) they come out close; for other tiers they follow the tier.
- The badge box is 64x79 (the board's 34:42 viewBox) rather than 64x80.
- Spark colours `warn`, `success` and `colorScheme.primary` stand in for the board's `FBBF24`, `10B981` and `50C878`.
- Ripple centre: where the frames meet, as the solo card centres them on its hero. The board centres them mid-card.
- Milestones are 7, 30 and 100 as the prompt says, not the eight in `kStreakMilestones` (1, 3, 7, 14, 30, 50, 100, 365).

## Out of scope (not built)

The waiting state (I finished, my buddy has not); the wolf avatar (only the `rigFor` seam); any change to the circle `StreakBadge` elsewhere; any change to the solo card. One existing behaviour, noted but not changed: a buddy who left still gets the solo card's "Great workout with <name>" line.

## Not verified without a device

Frame times, and how these look on the phone: the core's breath, the glow blur, the cream stroke, the tint, and the hop and tilt together. Also the live data path: that `ring_color` and the pair streak resolve for a real pair, and that the finish result's `streak_id` matches the one read at open. The tests use fakes for all of these.

```bash
flutter build apk --release --obfuscate --split-debug-info=build/symbols --target-platform android-arm64
```
```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```
