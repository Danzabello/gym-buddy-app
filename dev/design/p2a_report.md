# P2a report: keeper colour maps

Branch `p2a-keeper-maps`, one code commit on top of the inventory commit. No screenshots taken.

## What moved

New file `lib/theme/keeper_colors.dart` with these maps, values copied exactly from `p2a_inventory.md`:

- `scheduleTypeColors`: name to `MaterialColor` (Strength blue, Cardio red, HIIT orange, Leg Day purple, Upper Body teal, Full Body indigo, Yoga green, Other grey). The two scheduling sheets now read `scheduleTypeColors[type['name']]` and no longer carry a `'color'` entry.
- `historyTypeColors` plus `historyTypeDefault`: lower-case keys, shade 600, including the `weights` and `legs` aliases. Used by `workout_history_sheet._getWorkoutColor` and `completed_workouts_section._typeColor`.
- `achievementCategoryColors` plus default: used by `achievements_page._categoryAccent`.
- `achievementToastRarityColors` plus default: used by `achievement_toast._rarityColor`. Kept separate from the category map.
- `borderColors`: one map replacing three copies (`friends_page_modern.dart` twice, `profile_view_dialog.dart` once).

The two workout maps are two sets on purpose, to be merged after a mockup is approved. Not touched: the achievements page `_rarityColor` and its `0xFFD97706`, the Coach Max gradient, avatars, `app_theme.dart`.

CLAUDE.md: Raw hex rule now lists `lib/theme/keeper_colors.dart` as a third place, with the stated reason and the note that the two workout maps are two sets for now. Nothing else changed there.

## Files changed

`lib/theme/keeper_colors.dart` (new), `schedule_workout_sheet.dart`, `quick_schedule_sheet.dart`, `completed_workouts_section.dart`, `workout_history_sheet.dart`, `achievements_page.dart`, `achievement_toast.dart`, `friends_page_modern.dart`, `profile_view_dialog.dart`, `CLAUDE.md`, and this report.

## Verification

- `flutter analyze`: no issues, before and after.
- `flutter test`: 967 passed before, 967 passed after.
- Colour-literal check (every `Color(0x...)` and `Colors.*` in the 8 touched lib files, before vs after): the diff contains only removals or lower counts. Removed: the 8 scheduling `Colors.*`, the two history lookups' shade-600 literals, 9 category accents, 5 toast rarity colours, the three border-map copies (24 entries). Nothing was added or changed in those files. Every removed value appears in `keeper_colors.dart` (checked by listing its literals). Counts that dropped but not to zero are the same hexes also used elsewhere in those files (for example `0xFF7C3AED` 6 to 4 and 3 to 2): only the map entries went.
- Shade note: the history map uses `Colors.red.shade600` where the old code had `Colors.red[600]!`. Same value; `.shadeN` is a const getter, so the map can be built without the `!`.

## Surprises

1. `completed_workouts_section._typeColor` had no `weights` or `legs` aliases; `workout_history_sheet` did. Sharing one history map gives the completed section those two aliases. The app never writes either type (the selection modal writes `strength`, `cardio`, `hiit`, `yoga` and others), so this only matters for legacy rows. If you want zero difference even there, the completed section would need its own alias-free lookup.
2. The decision text said "option 1" but described two named maps (my option 3). I followed the description.
3. `workout_card._getWorkoutColor` still does not exist. Four doc comments in the two scheduling sheets and the two history files still mention it; I left them as they were (out of scope). No screen needs a visual check except the legacy-alias case in item 1.
