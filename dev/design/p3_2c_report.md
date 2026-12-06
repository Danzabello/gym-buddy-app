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

# Part 3: Shop chips, Choose Workout, clay die

## Files
`pages/shop_page.dart`, `widgets/clay_die.dart` (new), `widgets/workout_selection_modal.dart`, `test/clay_die_test.dart` (new), `CLAUDE.md` (raw-hex line now "eight places", adding `clay_die.dart`).

## Shop
- Exactly six chips, in this order, so the mapping was unambiguous: All -> storefront_rounded, Frames -> filter_frames_rounded, Badges -> military_tech_rounded, Emojis -> emoji_emotions_rounded, Avatars -> face_rounded, Ring Colors -> trip_origin_rounded. Each chip is a `Tab` whose child is a Row of an 18 px icon and the label (a Tab with both icon and text would stack them and grow the bar).
- Equip toast: "<name> equipped!" (the ring-colour special case that swapped in a glyph is gone). Coins line: the 💪 is dropped.

## Clay die
- `ClayDie(size, topPips, rollTrigger, rollOnMount)`: painted on the 48x48 viewBox exactly as specified (shadow, three gradient faces, edge stroke, pips by affine transform, fixed left and right pips). Raw hex stays in this file only.
- Roll: 900 ms controller, the seven keyframes with ease in-out, origin at 50% / 90%, offsets as fractions of size; at 420 ms the top face swaps to a random different count (the formula cannot return the current one). Restarts on a new trigger, never loops, controller disposed. With `disableAnimations` it swaps at once and never moves.
- I added one parameter you did not ask for: `rollOnMount`. Rolling replaces the Feeling Lucky banner with the result card at once, so the banner die can never be seen rolling. The 16 px die in the result chip is new on screen after a roll, so it rolls once when first shown. The Re-roll die (20 px) rolls on its trigger.

## Choose Workout
- Banner die 40 px, chip die 16 px, Re-roll die 20 px before the label. Let's Go! 💪 is now `fitness_center_rounded`. "Test (15 min)" has no 🧪.
- Shake removed entirely: controller, animation, three AnimatedBuilders, and the now-unneeded ticker mixin. Taps bump a `_dieRoll` counter instead.
- Category tiles: tint (0.12 alpha) and icon use `workoutColor(category: key)`, existing Material icons kept. **Surface note:** the tile surface is `cardBackground` in the file, not `claySurface`; I left it as it was.

## Checks
- New `test/clay_die_test.dart` (4 tests): renders at 16, 20, 40; all six pip counts paint; a roll swaps to a different count and settles; with disableAnimations the pips swap and the transform stays identity. No existing test pinned the old emoji strings, so none needed changing.
- analyze clean, 983 tests pass.
- Raw-hex audit (same scope as before, plus `clay_die.dart`, now allowed): **46** lines against 45 at the last count. The die added none outside its own file (6 lines carry its hex there). The +1 is `custom_streak_selector.dart` (2 to 3): the Coach Max gradient on the 16 px "joins automatically" circle from 3.2c part 1, one more Coach Max pair, not a new colour.

## Still emoji elsewhere (not touched)
All Streaks header flame and pencil, streak-complete sheet flame, achievements flame and category emoji, Friends labels (🔥, ⭐, 👑), workout celebration trophy and text, check-in sheet emoji data, avatar_catalog emoji, shop item emoji (`item.emoji` previews), Coach Max chat lines and tips.

# Part 3b

The dashboard Coach Max header (36 px) now uses `AnimatedCoachMax` at its defaults (animate true, mood idle), still in the ClipOval, gradient and AI badge. All other sites stay `animate: false`. Reduced motion, ticker stop and disposal needed no new code: the widget reads `MediaQuery.disableAnimations` itself and stops its ticker, its `SingleTickerProviderStateMixin` mutes the ticker when the page is off-screen (TickerMode), and `dispose` disposes the controller. Two tests added to `coach_max_face_only_test.dart` (animates and disposes cleanly; stands still with disableAnimations). analyze clean, 985 tests pass.

# Part 4: Coach Max circle, teal glow (E1)

## Gradient audit before editing
Every use of 1D4ED8 / 7C3AED / `_kBrandGradient` in the repo:
- Coach Max circles, in the list, now changed: dashboard header (36), dashboard wheel avatar (Coach Max only), All Streaks row (40), selector locked fifth circle (46), selector Coach Max row (38), selector "joins automatically" circle (16), plus the `_kBrandGradient` const in `home_screen.dart` (deleted).
- **Coach Max circle NOT in your list, left alone:** `pages/notifications_page.dart` (about line 689), the Coach Max avatar in the notification rows, still the blue-purple gradient, so it now differs from the rest. Say if you want it moved to the helper too.
- **Not Coach Max circles, left alone:** All Streaks "Close" button; profile view dialog header band and its "Close" button; Friends empty-state icon circle and the "Invite a Buddy" button. `keeper_colors.dart` 'purple' (7C3AED) is an avatar-border colour, unrelated.

## Changes
- New `lib/widgets/avatars/coach_max_circle.dart`: `coachMaxCircleDecoration(context)` (circle, opaque `claySurface` base, RadialGradient centre (0, -0.08), radius 0.736, info at 75%, info at 35%, claySurface, stops 0, 0.45, 1) and `coachMaxRingDecoration(context, size)` (accent ring, `colorScheme.primary` at 60%, width 2 from 36 up, 1.5 from 24 to 35, 1 under 24). Tokens only.
- Sites: fill via the helper, ring as `foregroundDecoration` so it draws over the figure. The dashboard fill keeps its clay shadow (`copyWith(boxShadow: ...)`). Wheel avatar and the two list circles apply it only when the row is Coach Max. The old 1.5 px card-border on the locked fifth circle is replaced by the ring. Completed Workouts (26 px) keeps its tinted-info fill and gets the ring only. AI badges, `faceOnly`, the figure and `ClipOval` unchanged; animate flags unchanged.
- Deleted `_kBrandGradient`.
- Tests: `test/coach_max_circle_test.dart` builds the decorations at 16, 26, 36, 40, 46 and 84 px on all three skins, checks the opaque claySurface base and the glow and ring colours, and the width rule. No existing test pinned the old gradient colours.
- **CLAUDE.md not changed.** 1D4ED8 and 7C3AED are still used in 11 lines (the leftovers above), so the "Coach Max gradient" raw-hex entry has to stay. Note that the Rules text "scoped to his badge/avatar" is now out of date: its remaining uses are the notification avatar and brand buttons/headers. Your call whether to retire those or reword the rule.

Raw-hex audit (same scope as before): **40** lines against 46 at the last count.

# Part 4b

The notification-row Coach Max avatar (`_CoachMaxAvatar` in `notifications_page.dart`) now uses `coachMaxCircleDecoration` and `coachMaxRingDecoration(context, size)` (as foreground), like the other seven sites; figure, ClipOval, size and AI badge unchanged, other notification avatars and the kind-colour map untouched, CLAUDE.md untouched. No test added: the avatar is a private class inside the notifications page file, so it cannot be built on its own without making it public or pumping the whole page; the helper itself is covered by `coach_max_circle_test.dart`. Raw-hex audit: **39** lines against 40 (the Coach Max gradient line here is gone). analyze clean, 989 tests pass.

# Part 5: Friends, dialogs, leftover purple

## Sites changed
- **New** `widgets/quiet_close_button.dart` (full width, padding param default 13, radius 12, claySurface fill, cardBorder border, "Close" 14 px w700 onSurface, `onTap` default pops). Used by All Streaks and the profile dialog.
- **friends_page_modern.dart:** BEST BUDDIES label is `star_rounded` 14 plus the text in `warn` (the "not themed per accent" comment was already dropped in 3.2b part 1, so nothing left to update there); the crown is a 20 px circle (claySurface, 1.5 px warn border) with `workspace_premium_rounded` 13 in warn at top -9 / right -8; the streak line is a Row (fire icon 13 in warn, then the same orange text style, in a `Flexible` with ellipsis so a long "top buddy" line cannot overflow); "On streak" plus a 12 px fire icon in warn (On break and Streak at risk unchanged); empty-state circle is the clay gradient with a 2 px accent ring at 60% and `group_add_rounded` in `colorScheme.primary`; Invite a Buddy is `streakOrange` with `readableForeground` label and icon, padding, radius and size kept.
- **all_streaks_dialog.dart:** header flame is `local_fire_department_rounded` 22. **Colour differs from your note:** you said white because the band was white on orange, but since 3.2b part 2 the band's text is `readableForeground` (dark ink on warn to orange), so the icon uses that same colour to match the title. Tip pencil is `edit_rounded` 13 in subtleText. Close is the quiet button.
- **profile_view_dialog.dart:** header band is the clay gradient with a 1.5 px bottom border in primary at 50%. A bottom-only border cannot take a borderRadius, so the band is wrapped in a `ClipRRect` with the dialog's top radius. Inside it: name `onSurface`, @username `subtleText`, close X icon `onSurface` on an `onSurface` 12% disc (were white on purple). Close is the quiet button (padding 14). The `'purple'` avatar-border colour in `keeper_colors.dart` is untouched.
- **streak_complete_sheet.dart:** the circle fill was already tokens (accent to success, from 3.2b), not raw hex 10B981/059669 as your note said. It is now `success` to `Color.lerp(success, black, 0.2)`; flame icon `local_fire_department_rounded` 40 in `readableForeground(success)`; glow and scale animation kept.

## Raw hex
`1D4ED8` now appears nowhere in lib. `7C3AED` appears only as `'purple'` in the `keeper_colors.dart` border map (and as the signalBlue `secondaryAccent` in `app_theme.dart`). So the "Coach Max gradient" is gone from CLAUDE.md: the entry in the raw-hex line, the separate Rules bullet "scoped to his badge/avatar" and the NEVER-list mention. The raw-hex line now reads "seven places" (avatars, keeper_colors, tier_style, onboarding_theme, weekly_plan_dialog, streak_sort, clay_die) and the reasons that referenced the gradient were reworded. Everything else on that line is unchanged.

Raw-hex audit (same scope as before): **** lines against 39.

## Tests
No existing test pinned the removed strings. New `test/quiet_close_button_test.dart` (builds, tap pops; custom onTap replaces the pop). **Skipped:** a test for the crown, streak line and status chip: they are built inside the Friends page's private `_row` and sheet methods, which need the whole page state with its Supabase-backed services and providers, so they cannot be pumped alone. analyze clean, 991 tests pass.

# Part 2: Achievements, emoji out (option A, category icon per row)

Branch `p2c-icons`, three local commits on top of `9fde15b`: helper, page, toast. `Achievement.icon`, `achievement_service.dart` and the database are untouched; the emoji stays in the data and the UI no longer draws it.

## Helper
`lib/theme/achievement_icons.dart` has `achievementCategoryIcon(String? category)`: streak `local_fire_department_rounded`, workout `fitness_center_rounded`, coop `handshake_rounded`, social `group_rounded`, milestone `military_tech_rounded`, prestige `diamond_rounded`, loyalty `shield_rounded`, fun `casino_rounded`, avatar_unlock `face_rounded`, anything else or null `emoji_events_rounded`. New `test/achievement_icons_test.dart` covers every category plus null and an unknown value.

## Sites changed
- **achievements_page.dart, top coin earners row (was `Text(a.icon)`):** category icon 20 px in the category accent (`_categoryAccent`), same slot.
- **achievements_page.dart, achievement row (was `Text(dimmed ? '🔒' : a.icon)`):** locked rows show `lock_rounded` 20 px in `subtleText`; unlocked rows show the category icon 20 px in the row's `accent` (the same colour as the 3 px left stripe). The 0.4 opacity on dimmed rows is unchanged.
- **achievements_page.dart, `_categoryMeta`:** now `static final`, built from the helper (icon plus the same labels), with `avatar_unlock` added as "Avatars". The "default" is the helper's trophy fallback at lookup, not a map entry, because the By Category tile iterates the map and a default entry would add a tenth chip. The chip icon is 14 px, accent when the count is above 0, `subtleText` when 0 (the count text already did this). The tile now has nine chips in the same row, so each is narrower; check the "Avatars" label fits.
- **achievement_toast.dart (was `Text(a.icon)`):** category icon 24 px in the toast's existing `color`, same 48 px bubble, same animation.

## Stat tiles and sheet headers
Your note placed `📊`, `🔥` and `⚡` (lines ~267, ~343, ~445) on `_bentoStat`; they are `_SheetHeader` calls. Only the XP tile (~844) is a `_bentoStat`. None of the emoji meant anything other than the obvious, so I did not stop.
- **Overall progress sheet:** `bar_chart_rounded` 26 in `statusInfo` (the colour of that sheet's progress bar).
- **Streak milestones sheet:** the streak category icon, `local_fire_department_rounded` 26 in `action` (the sheet's own accent).
- **XP & level sheet:** `bolt_rounded` 26 in `statusInfo` (the sheet's ring colour).
- **XP Earned tile:** `bolt_rounded` 16 in `statusSuccess` (the tile's value colour).
- `_bentoStat` and `_SheetHeader` now take a required `iconWidget`; the unused `String icon` parameter is gone (analyze flagged it).

## Left over
One emoji remains in the two files: `Text('🔥')` at `achievements_page.dart:983`, the 48 px watermark at 6% opacity behind the Best Streak tile. It is decoration, not `a.icon` or a stat or sheet icon, so it was outside this prompt. Swapping it for a 48 px `local_fire_department_rounded` at the same 6% is a one-line change if you want it. Em dashes and middle dots in text are not emoji and were left. Other screens untouched.

## Checks
No existing test pinned the old emoji strings, so none was changed. analyze clean, 993 tests pass (991 plus the 2 new). `flutter build apk --release --target-platform android-arm64` built (30.4 MB), not installed.

Raw-hex audit: the previous parts left their number blank ("****") and I could not recover the exact scope, so I counted with my own command (`Color(0x..)`, `0xFF......` and `#......` in lib, minus the seven allowed places): **137** lines at `9fde15b` and **137** after Part 2. No raw hex added or removed; all new colours are tokens.

Part 2b: the Best Streak watermark at `achievements_page.dart:983` is now `local_fire_department_rounded` 48 px in `onSurface` at 6%, same position; that was the last emoji in the two files. analyze clean, 993 tests pass, not built.

# Part 6: Coach Max service lines, emoji out

`lib/services/coach_max_service.dart` only. 27 of the 46 line strings carried an emoji (the 🔥🔥🔥 line is one string); the emoji and the one space before it are removed, nothing else. `coach_tips.dart`, `coach_comments.dart` and `workout_checkin_sheet.dart` are untouched, and the unreachable lines are kept. The debug log lines above the tables keep their emoji; they are not on screen.

## The 4 first-time lines (269-272)
Before:
- `"Welcome to the team! Let's start your fitness journey! 🚀"`
- `"Ready to build something great? Let's get started!"`
- `"Day 1 starts now! You've got this! 💪"`
- `"Every champion started somewhere. Today is your day!"`

After:
- `"Welcome to the team! Let's start your fitness journey!"`
- `"Ready to build something great? Let's get started!"`
- `"Day 1 starts now! You've got this!"`
- `"Every champion started somewhere. Today is your day!"`

## Lines changed by more than the emoji and a space
None. Two lines now end without punctuation because the emoji was their only ending; I left them as they are, since the instruction was to fix only broken punctuation and nothing is broken: `"Hey! Ready when you are"` (244) and `"Take your time, I'll be here"` (246). Say if you want a full stop on them.

## Checks
No existing test pinned an emoji string (`coach_max_service_test.dart` and `notifications_page_test.dart` touch the service but not these lines). New `test/coach_max_lines_no_emoji_test.dart` reads the service source from the MOTIVATIONAL MESSAGES header to the end and fails on any character in the common emoji ranges, the variation selector or the zero-width joiner; it fails on the old file and passes on the new one. It reads the source because the line tables are private and the service needs a live Supabase client to construct. analyze clean, 994 tests pass.

# Part 7: check-in sheet messages, emoji out

`lib/widgets/workout_checkin_sheet.dart` only. Message text, order, the 5-minute rotation, the `millisecondsSinceEpoch % 10` start and the `AnimatedSwitcher` (key still `_hasReachedGoal ? -1 : _currentMessageIndex`) are unchanged. The audit file was committed first, on its own.

## Mapping (all `_rounded`)
Before the goal (10, in order): fitness_center, local_fire_department, bolt, sports_gymnastics, speed, rocket_launch, gps_fixed, sports_mma, star, pets.
After the goal (6, in order): local_fire_department, celebration, workspace_premium, military_tech, fitness_center, star.

No deviation from your mapping. Each icon is drawn at 24 px in a 40 px circle with the clay gradient `claySurfaceLight` to `claySurface` (the pair the dashboard discs use; no shadow, since the brief named only the gradient). The icon is `colorScheme.primary` before the goal and the `warn` token after it, chosen by `_hasReachedGoal`, not by index. The message box fill, border, tint and padding are untouched, and so is every other colour in the file (3.2e).

Structure: the two lists changed from `List<Map<String, String>>` with an `emoji` field to `List<(IconData, String)>` records, and a small `_message` getter picks the list by `_hasReachedGoal`, replacing the two repeated ternaries in the Row. `app_theme.dart` is now imported for `AppColors`.

## Emoji left in the file (not changed)
- Line 412: `widget.workoutEmoji ?? '💪'`, the workout-type emoji in the sheet header, passed in by the caller (the schedule data), plus its `'💪'` fallback.
- Line 429: `'✓ Goal reached!'`. The check mark is a text symbol, not a colour emoji, but it is in the dingbats range the tests treat as emoji.
- Debug log strings and comments only, none on screen: 71, 171, 180, 196, 205, 211, 255, 260, 266, 277, 285, 299, 317 (❌ ⚠️ ✅).

## Checks
No existing test pinned these strings. New `test/checkin_sheet_messages_test.dart` reads the source (the lists are private to the sheet's State, same approach as part 6): 10 and 6 entries, each with a `_rounded` icon and non-empty text, no emoji in any text, and no `'emoji':` field left. analyze clean, 997 tests pass. Raw-hex count (my own command, same as part 2): **137**, no change; the sheet has no raw hex lines. `flutter build apk --release --target-platform android-arm64` built (30.4 MB), not installed or run.
