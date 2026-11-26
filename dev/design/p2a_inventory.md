# P2a inventory: keeper colour sets

Branch `p2a-keeper-maps`. Baseline: `flutter analyze` no issues, `flutter test` 967 passed.
Read-only; no source changed. Result: **Set 1 copies differ. Stopped here.**

## Set 1: workout-type hues (DIFFER)

### Definitions

| Where | Shape | Values |
|---|---|---|
| `lib/widgets/schedule_workout_sheet.dart:76-83` | list of maps `{name, icon, color}`, raw `MaterialColor` | Strength blue, Cardio red, HIIT orange, Leg Day purple, Upper Body teal, Full Body indigo, Yoga green, Other grey |
| `lib/widgets/quick_schedule_sheet.dart:70-77` | same list, same values | identical to the above |
| `lib/widgets/completed_workouts_section.dart:55-67` `_typeColor(String?)` | switch, shade 600, default green | cardio red, strength blue, leg day / lower body orange, upper body purple, full body indigo, hiit deepOrange, yoga teal, default green |
| `lib/widgets/workout_history_sheet.dart:398-412` `_getWorkoutColor(String)` | switch, shade 600, default green | cardio red, strength / weights blue, legs / leg day / lower body orange, upper body purple, full body indigo, hiit deepOrange, yoga teal, default green |

Lookups: `workout_history_sheet.dart:294` (`_getWorkoutColor`), `completed_workouts_section.dart:331,485` (`_typeColor`). The two scheduling sheets read `color` from their own list (call sites use `[400]` / `withOpacity` per the brief).

### Differences between copies

| Type | schedule + quick_schedule sheets | completed_workouts_section / workout_history_sheet |
|---|---|---|
| HIIT | `Colors.orange` | `Colors.deepOrange[600]` |
| Leg Day | `Colors.purple` | `Colors.orange[600]` |
| Upper Body | `Colors.teal` | `Colors.purple[600]` |
| Yoga | `Colors.green` | `Colors.teal[600]` |
| Other / default | `Colors.grey` | `Colors.green[600]` |
| Strength, Cardio, Full Body | blue, red, indigo | blue, red, indigo (agree) |

So a Leg Day workout is purple when scheduled and orange in history; Yoga is green when scheduled and teal in history, and so on. Within each pair the two copies agree (the two sheets are identical; the two history lookups differ only in extra aliases: `weights`, `legs`).

### Not found (brief named them, no type colours exist)

- `workout_card._getWorkoutColor`: there is no `workout_card.dart` and no such function. Only doc comments in four files mention it (`completed_workouts_section.dart:54`, `quick_schedule_sheet.dart:67`, `schedule_workout_sheet.dart:73`, `workout_history_sheet.dart:397`). `workout_schedule_card.dart` has no type colour.
- `workout_history_list.dart`: only `appColors.streakOrange` (themed), no type colours.
- `workout_calendar.dart`: no type colours (all `AppColors`).
- `buddy_profile_sheet.dart`: `Colors.blue/orange/purple/green [600/700]` at lines 101, 149, 193, 250, 276, 289, 295, 324, 335, 352 are icon and button accents, not keyed by workout type. Not a copy of the set.

## Set 2: achievement accents and rarity (separate maps, values differ by design)

`lib/pages/achievements_page.dart:234-245` `_categoryAccent`:
streak `0xFFF97316`, workout `0xFF3B82F6`, coop `0xFF10B981`, social `0xFFA855F7`, milestone `0xFF14B8A6`, prestige `0xFFEC4899`, loyalty `0xFFEF4444`, fun `0xFFEAB308`, default `0xFF6B7280`.

`lib/widgets/achievement_toast.dart:86-94` `_rarityColor`:
uncommon `0xFF2E7ABF`, rare `0xFF7C3FC1`, epic `0xFFC1263F`, legendary `0xFFC8941A`, default `0xFF6B8C6B`.

Note: `achievements_page.dart:206-216` has its own `_rarityColor`, which is **themed** (accent palette `statusInfo` with alpha) except `legendary` = `0xFFD97706` and a themed default. The brief names only the toast's rarity colours, so the page's one raw rarity hex (`0xFFD97706`) is outside this scope unless the owner says otherwise.

## Set 3: avatar-border colour map (all three copies MATCH)

Identical in `lib/widgets/friends_page_modern.dart:80-89`, `lib/widgets/friends_page_modern.dart:1206-1215`, `lib/widgets/profile_view_dialog.dart:24-33` (all `static const Map<String, Color> _borderColors`):
gold `0xFFFBBF24`, purple `0xFF7C3AED`, blue `0xFF3B82F6`, green `0xFF10B981`, orange `0xFFF97316`, red `0xFFEF4444`, pink `0xFFEC4899`, teal `0xFF14B8A6`.

## Stop reason

Per the brief ("If copies of the same set have different values, STOP after the inventory, do not pick one"), nothing was created or replaced. Sets 2 and 3 are consistent and ready; Set 1 needs an owner ruling (see report).
