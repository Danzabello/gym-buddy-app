# P2a report: stopped after inventory

Branch `p2a-keeper-maps` (from `main`). No source or CLAUDE.md change; nothing moved. Baseline: `flutter analyze` clean, `flutter test` 967 passed (no "after" run needed, no code changed).

## Why stopped

The brief says to stop, and not pick one, if copies of a set differ. Set 1 (workout-type hues) differs. Full table in `dev/design/p2a_inventory.md`.

- Scheduling sheets (`schedule_workout_sheet.dart:76`, `quick_schedule_sheet.dart:70`): HIIT orange, Leg Day purple, Upper Body teal, Yoga green, Other grey. Plain `MaterialColor`.
- History lookups (`completed_workouts_section.dart:55`, `workout_history_sheet.dart:398`): HIIT deepOrange 600, Leg Day orange 600, Upper Body purple 600, Yoga teal 600, default green 600.
- Only Strength blue, Cardio red and Full Body indigo agree. A Leg Day session is purple when scheduled and orange in history. Making these one map necessarily changes pixels in one place or the other.

Also, `workout_card._getWorkoutColor` does not exist; only doc comments mention it. `workout_history_list.dart`, `workout_calendar.dart` and `buddy_profile_sheet.dart` have no type-colour copies.

## Decision needed from the owner

Pick one for the shared workout-type set:
1. Scheduling palette (orange HIIT, purple Leg Day, teal Upper Body, green Yoga, grey Other) everywhere. History screens change.
2. History palette (deepOrange HIIT, orange Leg Day, purple Upper Body, teal Yoga, green default, shade 600) everywhere. Scheduling sheets change.
3. Two named maps (`scheduleTypeColors`, `historyTypeColors`), no visual change, duplicates removed within each pair. This is the only option that keeps P2a "no pixel change".

Also say whether history's extra aliases (`weights`, `legs`) stay, and whether the achievements page's raw `legendary` `0xFFD97706` (themed `_rarityColor` there) is in scope.

## Ready to proceed

Sets 2 and 3 are consistent. Set 3's three copies are identical (8 entries). Set 2 stays as two maps (category accents, toast rarity). I held them back so P2a lands as one commit once Set 1 is ruled. Option 3 above lets everything go in one pass with zero colour change.

## Value-check

Not run: no `lib/` file touched.

## Surprises

The "keeper" doc comments reference a function that was removed or renamed, and the two history copies already differ from the scheduling copies, so the inventory premise ("copies of the same set") did not hold.
