# Step 3.2c part 1: Coach Max face and tray/selector icons

Branch `p2c-icons` off `p2b-colours`. Local commits only. analyze clean, 979 tests pass (978 plus the new smoke test).

## Step 0: emoji on screen at the listed places
Line numbers are from before the edits.

| File | Emoji | Size | Container |
|---|---|---|---|
| `home/dashboard_page.dart` Coach Max header | 🤖 | font 16 | 36 px brand-gradient circle |
| `home/dashboard_page.dart` wheel avatar | 🤖 | font size*0.4 | `size` px circle, brand gradient when Coach Max |
| `home/all_streaks_dialog.dart` row | 🤖 | font 20 | **40 px** (not 44) circle, brand gradient for Coach Max |
| `widgets/custom_streak_selector.dart` locked fifth circle | 🤖 | font 20 | 46 px brand-gradient circle |
| `widgets/custom_streak_selector.dart` Coach Max row | 🤖 | font 18 | **38 px** brand-gradient circle |
| `widgets/custom_streak_selector.dart` label "Coach Max joins automatically" | 🤖 | inline in 10 px text | none |
| `widgets/completed_workouts_section.dart` Coach Max card | 🤖 | font 14 | 26 px circle, **tinted info (`tint(statusInfo)`), not the brand gradient** |
| `home/dashboard_page.dart` tray ACTIVE WORKOUT, WORKOUT INVITE, ALL MILESTONES, NEXT MILESTONE | 🏋️ 📨 👑 🏆 | font 17 | 38 px clay disc via `_trayGlyph` |
| `home/dashboard_page.dart` week strip checked day | 🔥 | font 14 | 30 px streakOrange gradient disc |
| `widgets/custom_streak_selector.dart` row subline | 🔥 | inline in 9 px text | none |
| `widgets/custom_streak_selector.dart` all-assigned state | ✅ | font 32 | none |

Still calling `_trayGlyph` after the swaps: **one site**, the "No active streaks yet" empty state (`_trayGlyph('🔥')`). It was not on the list, so `_trayGlyph` is **not deleted**.

Other 🤖/🔥 on screen not on your list, left alone: `all_streaks_dialog.dart` header 🔥, `streak_complete_sheet.dart` 🔥 (32), `data/avatar_catalog.dart` robot avatar emoji (data, P6).

## Changes
1. `AnimatedCoachMax` gets `faceOnly` (default false). When true the painter clips to its box, then scales by size/180 and translates (-30, -62) instead of size/240. Nothing else in the painter changed (`shouldRepaint` also compares the flag).
2. Every listed 🤖 is now `AnimatedCoachMax(size: <circle diameter>, animate: false)` inside `ClipOval`, in the existing circle (gradients and AI corner badges untouched). All are 24 px or more, so full figure, except the label.
   - The label now starts with a 16 px brand-gradient circle holding `faceOnly: true`, then plain text.
   - Completed Workouts (26 px) keeps its tinted-info circle, since that site is not the brand gradient; the robot fills it.
3. Tray discs use `_trayIconGlyph`: fitness_center_rounded (streakOrange), mail_rounded (info), workspace_premium_rounded and emoji_events_rounded (each keeps its role colour). Week strip checked day: `local_fire_department_rounded`, size 18, `readableForeground(streakOrange)`.
4. Selector: streak line is a Row with `local_fire_department_rounded` (12, `warn`) and "N day streak" in the same style; the all-assigned ✅ is `check_circle_rounded`, 32, `colorScheme.primary`.
5. New `test/coach_max_face_only_test.dart`: faceOnly builds at 16 and 40 px.

Skipped or not touched: Coach Max chat lines and tips, Shop, Achievements, Friends labels, Choose Workout, workout emoji data, colour work.

# Part 1b

- The "No active streaks yet" empty state now uses `_trayIconGlyph(Icons.local_fire_department_rounded)`. The old glyph had no role (neutral clay disc), and so does the new one, so the disc looks the same; the icon takes `readableForeground` on the clay surface.
- `_trayGlyph` had no other caller (grep clean in lib and test), so it is deleted, and the doc comment on `_trayIconGlyph` no longer refers to it.
- Not touched: the All Streaks header flame and pencil, the streak-complete sheet flame, the avatar_catalog robot.
- analyze clean, 979 tests pass.
