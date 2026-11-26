# P2 Profile screen build: report

Branch `p2-profile`, cut from `p2a-keeper-maps` because that branch is not merged into `main`. One commit. Two commits (the build, then a fix for the Log Out position and the egg cancel on a card tap). Not pushed, not merged. No screenshots taken. No DB changes.

## Baseline and result

- Before: `flutter analyze` clean, 967 tests pass.
- After: `flutter analyze` clean, 973 tests pass (the second commit adds an assertion to an existing test, not a new test). That is 967, minus 20 removed tests for two deleted helpers (`levelGradient` 8, `titleIcon` 12), plus 26 new tests in `test/profile_page_test.dart`.

## Files

- `lib/theme/tier_style.dart` (new): `TierStyle` and `tierForLevel(level)`, using the old badge thresholds (91/76/56/46/26/11).
- `lib/widgets/profile_backdrop.dart` (new): `ProfileBackdropPainter`, which draws the glow, the six rings, the two spirals and the easter egg trace and spin.
- `lib/home/profile_page.dart`: the loader state is unchanged, except for one added achievements read and tab show/hide hooks. The loaded screen is now a public `ProfileView` widget, so tests can pump it without `Supabase.instance`. Taps go out as a `ProfileDestination` enum, and the page maps each value to its route, dialog or sheet. The skeleton now matches the new layout.
- `lib/home/logout_button.dart`: uses `AppColors.danger` in place of `0xFFE53935`.
- `lib/home_screen.dart`: imports the two new files. Drops the now unused `menu_card.dart` import and the dead `levelGradient` and `titleIcon` helpers, which only Profile used.
- `CLAUDE.md`: the raw-hex rule now names `lib/theme/tier_style.dart`.
- Tests:
  - `test/profile_page_test.dart` (new) covers tier boundaries, the buddy-avatar helper, tab content, the destination of each tap, and the egg (hit, miss, reduced motion, second open, cancel on leave or tab switch).
  - `test/profile_helpers_test.dart` loses the two dead helper groups.
  - `test/logout_button_test.dart` now pumps with the app theme, because the button reads `AppColors`.

## 1. Lifetime Workouts 0 while Top Categories counts 3

**Cause.** The two numbers come from different tables, filled by different check-in paths.

- **Workouts stat:** `WorkoutService.completedWorkoutCount` counts `workouts` rows with `status = 'completed'` where the user is the creator or the buddy. Only workouts run on the workout page (scheduled or buddy workouts) produce those rows.
- **Top Categories:** `get_favourite_categories` counts `workout_logs` for the current local month. Two paths write those rows:
  - a solo check-in, through `TeamStreakService.checkInAllTeams` and `WorkoutHistoryService.logWorkout`;
  - the cron's `_auto_credit`.
- **The two paths almost never overlap.** A solo check-in never creates a `workouts` row. A workout-page finish never writes a `workout_logs` row: `logWorkout` has one caller, and the server writes `workout_logs` only in `_auto_credit`.

So an account that only does solo check-ins shows 0 workouts and a full Top Categories card.

**Live check (read-only aggregate, counts only):** of 55 accounts, 6 have `workout_logs` rows but zero completed `workouts` rows, and 3 have both. Totals: 45 completed `workouts` rows and 28 `workout_logs` rows (7 auto-completed). Overlap: 1 `workout_logs` row, an auto-completed one, falls on the same local day as a completed `workouts` row for that user. That is probably the cron auto-crediting a stale session tied to a workout.

**Proposed fix (not done here):** make the stat count both sets in one small RPC (with the usual REVOKE/GRANT):

- completed `workouts` rows the user took part in;
- plus the user's `workout_logs` rows that are not auto-completed;
- plus auto-completed `workout_logs` rows only when no completed `workouts` row covers that session.

A plain sum of the two tables would double-count that one auto-credit case. Before choosing between this and having `_auto_credit` skip the log row for workout-backed sessions, read the live `process_stale_sessions` body to see which sessions it auto-credits.

**Related gap, also not fixed:** the dashboard's resumed-session path (`dashboard_page.dart` around line 3508) calls `checkInAllTeams` without `selectedTemplateId`. That path writes no `workout_logs` row, so the check-in is missing from Top Categories, History and either count.

## 2. Not matched to the mockup, or chosen where the prompt is silent

- **Progress destination, confirmed:** the old Progress row opened `WorkoutHistoryPage`, whose first tab is Calendar. The new Progress card opens the same page.
- **Emoji on the screen:** `UserAvatar` draws an emoji glyph when an avatar id has no illustration (the test hit-test showed one). That widget is unchanged and out of scope, but it means the screen is not strictly emoji-free.
- **Mockup file:** not on this machine. I built from the prompt text and kept sizes and paddings from the old page where the prompt gives none.
- **Achievements "X of Y":** no existing Profile read had it. I added one `AchievementService().getAll(strict: true)` call to the Profile load. That is two extra reads per load: the full `achievements` catalogue and the user's `user_achievements` rows. The card is a plain row, with no count and no bar, until the call answers. The count is not in the saved copy, so a first paint from the saved copy shows the plain row. If you would rather not pay for those reads, this can go back to a plain row.
- **Notifications On/Off:** not shown. It is not cheap: it needs the OS permission platform call and a `notification_settings` read, plus a re-read when returning from the settings page.
- **Log Out position:** it sits 16 px above the floating nav bar. The shell's Scaffold uses `extendBody`, so the body's bottom padding already includes the bar's height. The old page added another 62 on top of that, which was harmless only because it was scroll padding.
- **Egg cancel:** any card tap also cancels the egg, because a pushed page covers the screen while the tab still counts as shown.
- **Scrolling:** the header and the switcher are fixed, and only the tab body scrolls and pulls to refresh. This keeps the glow and rings centred on the avatar.
- **Glow:** the prompt names no radius. I used the outermost ring's radius (228 design px).
- **Scaling:** ring radii and spiral sizes scale with screen width / 390. Spiral centres are fractions of screen width and height.
- **Egg spin:** each spiral turns about its own centre.
- **Egg roll:** it rolls each time the Profile tab comes on screen (the tab is kept alive), and plays at most once per app session. The once-per-session flag is set only when the animation starts, so a roll cancelled during the 1.5 s wait does not use it up.
- **Progress card:** it now always shows, because it is the only way into history. With nothing logged this month it reads "Nothing logged yet this month". That wording is mine.
- **Cards:** these use the existing clay tokens (`claySurface`, `clayShadow()`) at radius 20, the existing slab radius, not the fallback spec.
- **Switcher track:** it is the theme's page background, one step darker than the section fill, and flat. Flutter has no inset shadow.
- **Bars:** the #1 bar uses `AccentPalette.gold`; the others use the muted text colour.
- **Level badge and chip text:** the dark number on the badge and the dark text on the tier 7 solid chip come from `AppColors.readableForeground(tierColour)`, which returns the near-black ink for all seven tier colours. The badge has a 2px ring in the page colour to separate it from the XP arc.
- **Removed with the XP card:** the "N XP to level N+1" line no longer appears anywhere on Profile.
- **Tests:** the destination tests check the enum each tap sends. The page's enum-to-route mapping is not pumped, because every destination page reads `Supabase.instance`.

## 3. Raw hex left on this screen

None in `profile_page.dart`, `logout_button.dart` or `profile_backdrop.dart`. The tier colours live in `tier_style.dart`, which is now on the allowed list. The near-black ink used for text on tier colours comes from `AppColors.readableForeground` in `lib/theme/app_theme.dart`, which is not new.

## Note

The prompt asked for the karpathy guidelines. CLAUDE.md names Ponytail as the one coding guide, so I followed Ponytail.
