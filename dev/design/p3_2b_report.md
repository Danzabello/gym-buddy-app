# Step 3.2b part 1: raw colours to tokens

Branch `p2b-colours` off `p2-profile`. Eight local commits, nothing pushed. `flutter analyze` clean, `flutter test` 973 pass.

Line numbers in the prompt were 10 to 22 lines stale in several files (friends, profile_view_dialog, achievements, all_streaks). Everything below is matched on content, with the current line.

Token words used: card = `cardBackground`, text = `colorScheme.onSurface`, subtle = `subtleText`, secondary = `AppColors.secondaryAccent`, CTA = `streakOrange`, accent = `colorScheme.primary`, clay surface = `claySurface`. All exist on all three skins. No token was added.

## Step 0, part 1: raw literals in the listed files (before any edit)

### streak_complete_sheet.dart
| Line | Literal | Use |
|---|---|---|
| 14 | Colors.transparent | sheet route background |
| 57 | Colors.white | sheet card fill |
| 61 | Colors.black @ 0.12 | shadow |
| 77 | Colors.grey[300] | drag handle |
| 91 | 10B981 to 059669 | icon gradient (the "green gradient") |
| 117 | 111827 | title text |
| 125 | Colors.grey[600] | subtitle text |
| 134 | FFFBEB | bonus pill fill (the "cream card") |
| 137 | F59E0B @ 0.4 | bonus pill border |
| 153 | 92400E | "+5 Bonus Coins" text |
| 160 | Colors.amber[700] | "Partner bonus awarded" text |
| 177 | Colors.white | button label |

### achievement_toast.dart
The rarity hexes are not in this file. Lines 88 to 89 read them from `achievementToastRarityColors` in `keeper_colors.dart`: uncommon 2E7ABF, rare 7C3FC1, epic C1263F, legendary C8941A, default 6B8C6B. Raw literals in the toast itself: 104 transparent, 110 1A1A2E (card), 162 white (name), 174 4ADE80 (XP), 185 FFC444 (coins).

### friends_page_modern.dart (current lines)
- Purple 7C3AED at 576 and 577 (View profile row; prompt said 587).
- Gold FBBF24 at 1318 (BEST BUDDIES label) and 1371 (top-friend border); prompt said 1340 and 1393.
- 1D4ED8 to 7C3AED Coach Max gradient at 1092 and 1132, left alone.
- 1D4ED8 at 1822 (prompt said 1844) is the solid fill of the search-result "Add" button (person_add icon, white label). It is **not** a Coach Max badge. Left alone as instructed; it is a plain blue button that still needs a decision.
- Also present, not listed, untouched: Colors.white on buttons and icons throughout.

### profile_view_dialog.dart
- Prompt said 167; the grey is at **157**: `Color(0xFF6B7280)` at 0.4 alpha, the fallback avatar-border colour in `_borderColor`.
- Not listed, untouched: 1D4ED8 to 7C3AED Coach Max gradients at 195 and 354; F97316 at 456, 460 and 494 (workout streak chip).

### shop_page.dart (current lines)
| Line | Literal | Use |
|---|---|---|
| 295 | FFFBEB | coin pill fill in purchase dialog |
| 297 | FDE68A | its border |
| 308 | D97706 | its price text |
| 332 | 3B82F6 to 8B5CF6 | Buy! button gradient |
| 346 | Colors.white | Buy! label |
| 395 | 3B82F6 | "Got it!" button fill in the not-enough-coins dialog |
| 402 | Colors.white | its label |
| 447 | D97706 | balance pill tint role |
| 661 | D97706 | item price text when affordable |

Line 395 is the only button on the not-enough-coins dialog and it only dismisses. It is not Shop's main action (Buy! at 332 is). I swapped it to the CTA token anyway, matching `notice_screens.dart`'s "Got it". **Say so if you want it back as a non-orange dismiss.**

## Step 0, part 2: workout type strings and the two 3.2a colour maps

What the app writes:

- **Scheduling** (`workouts.workout_type`, both schedule sheets): 8 strings, enforced by the `_enforce_workout_type_catalog` trigger: Strength, Cardio, HIIT, Leg Day, Upper Body, Full Body, Yoga, Other.
- **Choose Workout** (10 categories: Strength, Cardio, HIIT, Yoga / stretch, Outside, Sports, Swimming, Cycling, Martial arts, Recovery): the check-in session stores the **template name** as `workout_type` (live `workout_templates`: Running, Cycling, HIIT Circuit, Tabata Training, BJJ, Boxing, Kickboxing, MMA, Basketball, Hiking, Soccer, Volleyball, Foam Rolling, Sauna, Walking, Golf, Padel, Squash, Tennis, Full Body Strength, Lower Body Strength, Upper Body Strength, Swimming, Restorative Yoga, Stretching, Vinyasa Flow). The category key (strength, cardio, hiit, yoga, outside, sports, swimming, cycling, martial_arts, recovery) goes separately into `workout_category`.
- Legacy rows on live `workouts`: Strength 40, Buddy Workout 12, Upper Body 5, Cardio 3, Check-in 3, Leg Day 2, Yoga 2, Weights 1. The last three odd ones are legacy (Oct to Dec 2025), none written by current code.

Coverage of the 10 Choose Workout categories:

| Category | `scheduleTypeColors` (exact case: Strength, Cardio, HIIT, Leg Day, Upper Body, Full Body, Yoga, Other) | `historyTypeColors` (lowercase: cardio, strength, weights, legs, leg day, lower body, upper body, full body, hiit, yoga) |
|---|---|---|
| Strength | covered (blue) | covered |
| Cardio | covered (red) | covered |
| HIIT | covered (orange) | covered |
| Yoga / stretch | no (key is `Yoga`) | no (key is `yoga`; lowercase of the label is `yoga / stretch`) |
| Outside | default | default (green) |
| Sports | default | default |
| Swimming | default | default |
| Cycling | default | default |
| Martial arts | default | default |
| Recovery | default | default |

Caveats: `scheduleTypeColors` is only read by the two schedule sheets, which never offer the 10 categories, and it uses `!`, so it has no default at all. The history lookups use `workout_type`, which on the Choose Workout path is the template name, so nearly everything from that path (Running, BJJ, Vinyasa Flow, even Swimming and Cycling) falls to the default green; only a template literally named Strength, Cardio, HIIT or Yoga would match. Maps not changed.

## Step 1: swaps, before and after

All "after" values are Emerald Ink (other skins resolve their own).

### streak_complete_sheet.dart (commit f45def3)
- 91: 10B981 to 059669 gradient -> `colorScheme.primary` (50C878) to `AppColors.success` (10B981). Done.
- **Held:** 117 (111827 title -> text token), 134 (FFFBEB pill -> card), 153 (92400E -> subtle). The sheet itself is `Colors.white` at line 57, which was not on the list. The text token in Emerald Ink is cream F8E7C9; on the white sheet that is about 1.3:1, unreadable. Swapping only the pill leaves a dark pill on a white sheet. Question: should line 57 (and the grey and amber literals at 77, 125, 137, 160) become tokens too?

### shop_page.dart (commit 560c696)
- 295: FFFBEB -> `cardBackground` (123328). Same colour as the dialog, so the pill now reads through its border.
- 297: FDE68A -> `claySurface`.
- 308: D97706 -> `warn` (FBBF24).
- 395: 3B82F6 -> `streakOrange` (EA580C); white label goes 3.68:1 to 3.56:1.
- 447 (balance pill tint): D97706 -> `warn`. 661 (price): D97706 -> `warn`. Dropped the two "gold stays fixed" comments.
- **Held:** 332 Buy! gradient -> info + secondary, with a white label. White on info 5FA396 is 2.93:1 and on secondary A78BFA 2.72:1; it was 3.68:1 and 4.23:1.

### dashboard_page.dart (commit 7cc03a2)
- Removed `_kDangerBarStart` (FFB199) and `_kDangerBarEnd` (FF3B30). Fill is now the existing `danger` local. Track is `c.tint(danger, surface: surface)`, passed through a new optional `track:` on `_thinTrack`; the other caller (line 2629) keeps its default.
- **Behaviour change:** the bar no longer deepens from salmon to red as the deadline nears; it is one danger colour that only fills up. Eyeball this card.

### all_streaks_dialog.dart (commit ee20ea8)
- 41 rename icon: 3B82F6 -> `info`.
- 340, 345 Coach Max row tint and border: F97316 -> `warn` (alpha kept).
- 369 avatar ring gradient first stop: F97316 -> `warn` (sits behind the avatar, only the ring shows).
- 432 streak number colour: F97316 -> `warn`.
- **Held:** 88 Save button fill 3B82F6 -> info (white label, 2.93:1 vs 3.68:1); 206 header gradient first stop F97316 -> warn (white title and count on warn is 1.67:1, versus 2.8:1 today).
- 307 to 308 and 365 to 366 are Coach Max, untouched.

### custom_streak_selector.dart (commit ee20ea8)
- 302: F97316 -> `warn` on the "Assigned" count.

### notice_screens.dart (commit 6364e42)
- Removed `_kOrange` (F97316). Label (400) and button (421) now use `streakOrange`. Label style lost its `const`. White button label 2.8:1 to 3.56:1.

### Legendary gold, toast, achievements (commit 7e56d74)
- achievements_page.dart legendary D97706 -> `appColors.warn`. 770 (light-mode title) 6D28D9 -> `appColors.secondaryAccent`; the dark-mode branch is unchanged.
- achievement_toast.dart: background 1A1A2E -> `cardBackground`. `_rarityColor` now maps rare -> `info`, epic -> `secondaryAccent`, legendary -> `warn`, common and anything else -> `subtleText`. **`uncommon` has no token in your list**, so it still reads its `keeper_colors.dart` entry (2E7ABF). Please assign one.
- `keeper_colors.dart` was not touched. Its `achievementToastRarityColors` entries for rare, epic, legendary and `achievementToastRarityDefault` are now unused by the toast.
- Toast white name text sits on the card token (dark in Emerald Ink). XP 4ADE80 and coins FFC444 were not on the list and remain.
- Tests: `tint_contrast_test.dart` mirror of the legendary hue now reads `statusWarning`, and the toast test's `MaterialApp` now carries the `AppColors` extension (the toast reads it now). Both still pass.

### friends_page_modern.dart and profile_view_dialog.dart (commit 696605c)
- 576, 577 purple 7C3AED -> `secondaryAccent`.
- 1318, 1371 gold FBBF24 -> `warn`. Avatar-border maps untouched.
- profile_view_dialog 157 grey 6B7280 -> `subtleText` at 0.4.

### Stale comments (commit 0cc0c30)
Removed "Ruled a keeper alongside workout_card._getWorkoutColor" from the four files that carried it (there is no such function).

## Skipped: onboarding_theme.dart (whole file)
`kObBlue` (3B82F6) and `kObPurple` (8B5CF6) are consts that feed the `const` gradients `kGradient` and `kGradientDiag`. Those gradients sit behind white text and a white progress bar on the onboarding header band and the gradient button. Info and secondary would put white on 2.9:1 and 2.7:1. Nothing outside the file uses the names, so the blast radius is only this file, but it needs your call on the foreground. Not edited.

## Contrast summary (white label on token, Emerald Ink)
| Fill | White contrast | Dark ink 111827 |
|---|---|---|
| warn FBBF24 | 1.67 | 10.63 |
| info 5FA396 | 2.93 | 6.05 |
| secondary A78BFA | 2.72 | 6.52 |
| streakOrange EA580C | 3.56 | 4.98 |

`AppColors.readableForeground(fill)` would pick dark ink on the first three. It is the established helper but it changes unlisted label lines, so I did not apply it. It would unblock Shop 332, All Streaks 88 and 206, and onboarding.

## Verification
- `flutter analyze`: no issues. `flutter test`: 973 pass.
- Grep of the listed hexes: gone from dashboard, notice_screens, achievements_page, achievement_toast, custom_streak_selector, friends (only Coach Max 1D4ED8/7C3AED pairs remain), profile_view_dialog (only Coach Max and the unlisted F97316). Remaining, all held on purpose: streak_complete_sheet 120, 137, 156; shop_page 330; all_streaks_dialog 88 and 206; onboarding_theme 6 and 7.
- Not checked on device by me. Screens to eyeball are in the recap.

# Part 2: follow-ups

1. **onboarding_theme.dart**: nothing to revert, it was never edited in part 1 (`git diff p2-profile` is empty); `kObBlue` 3B82F6 and `kObPurple` 8B5CF6 are the original hex. Added `lib/onboarding/onboarding_theme.dart` to the raw-hex allowed line in CLAUDE.md (now "five places", with the reason).
2. **streak_complete_sheet.dart**: sheet Colors.white -> `cardBackground`; title 111827 -> `onSurface`; coin pill FFFBEB -> `claySurface`; "+5 Bonus Coins" 92400E -> `warn`. Also changed, because they would not read on the dark card: subtitle grey[600] -> `subtleText`, "Partner bonus awarded" amber[700] -> `subtleText`, pill border F59E0B@0.4 -> `warn`@0.4, drag handle grey[300] -> `divider`. Left alone: the "Thanks" button (success fill, white label, 2.5:1 as before) and the shadow. Please eyeball the button.
3. **readableForeground**, on exactly these, with the held fill swaps done now: Shop Buy! (gradient info to secondary, label on the midpoint); All Streaks Save (fill info, label on info); All Streaks header (gradient warn to streakOrange, title, count text and count-pill tint on the midpoint). In Emerald Ink all three resolve to dark ink.
4. **Shop "Got it!"**: now a `TextButton` in `colorScheme.primary`, no fill, no orange.
5. **keeper_colors.dart**: removed `rare`, `epic`, `legendary` and `achievementToastRarityDefault` (grep showed no other users). `uncommon` stays.

Still not done: onboarding gradient stays raw by decision. `flutter analyze` clean, `flutter test` 973 pass.

# Part 3: small follow-ups

1. **Toast uncommon** -> `colorScheme.primary`. `achievementToastRarityColors` had no other user, so the map and its comment are gone from `keeper_colors.dart` (the default constant went in part 2); the toast no longer imports `keeper_colors.dart`.
2. **Streak-complete "Thanks"**: label foreground is now `readableForeground(success)` (dark ink on 10B981). Nothing else on the sheet.
3. **Friends search-result Add**: fill `colorScheme.primary`; icon and label via `readableForeground(primary)`. The two Coach Max 1D4ED8 to 7C3AED pairs remain.
4. **Profile dialog workout streak chip**: F97316 -> `warn` in three places (chip fill 0.12 and border 0.2 alpha kept, streak number).
5. **Toast XP** 4ADE80 -> `colorScheme.primary`; **coins** FFC444 -> `warn`.

No swap landed below 3:1: all texts are on the dark card, or on a fill with `readableForeground`. Grep: 4ADE80 is left only in `app_theme.dart` (the success token definitions), FFC444 and the profile-dialog F97316 are gone, and 1D4ED8 in friends is only the Coach Max pairs. analyze clean, 973 tests pass.

# Part 4: unified workout colours

## Step 0: callers of the two old maps
- `scheduleTypeColors`: `schedule_workout_sheet.dart` and `quick_schedule_sheet.dart` (type chips; used `color[400]` and `withValues`).
- `historyTypeColors` / `historyTypeDefault`: `completed_workouts_section.dart` (`_typeColor`, used by the compact card and the expanded row) and `workout_history_sheet.dart` (`_getWorkoutColor`).
- No other place picks a workout colour. `workout_calendar.dart` and `workout_history_list.dart` show `workoutCategory` only as text (subtle or orange); they do not colour by type, so there was nothing to repoint there. I added no new colour use (no UI without a mockup).

## Does anything have workout_category?
- All four callers read the **`workouts`** table (`select('*')` in the history sheet, `getCompletedWorkouts` in `WorkoutService`). That table has no `workout_category`; its `workout_type` is one of the 8 schedule-sheet strings (plus legacy Buddy Workout, Check-in, Weights).
- `workout_category` exists only on `WorkoutLog` (`workout_logs`, the Choose Workout log). The calendar and the log list already select it but do not colour rows by it.
- So **every screen that picks a colour uses type only.** Getting category there would need a schema or RPC change, which is out of scope. The Choose Workout log (Swimming, Cycling, BJJ) has no coloured element today, so those categories will not appear in colour anywhere until a screen colours `WorkoutLog` rows; the lookup is ready (`workoutColor(category: log.workoutCategory)`).

## Changes
- `keeper_colors.dart`: removed `scheduleTypeColors`, `historyTypeColors`, `historyTypeDefault`. Added `workoutCategoryColors` (the 10 approved hexes), a private alias map (strength, leg day, legs, lower body, upper body, full body, weights, buddy workout -> strength; cardio; hiit; yoga and yoga / stretch -> yoga; other and check-in -> recovery) and `workoutColor({category, type})`: known category wins, else trimmed lower-case type alias, else recovery. Never null, no bang on the result.
- The four callers now call `workoutColor(type: ...)`. The schedule sheets use the plain `Color` (the `[400]` shade is gone). Resulting colours there: Strength, Leg Day, Upper Body and Full Body all share the strength blue; Cardio, HIIT, Yoga as palette; Other is the neutral recovery grey-green.
- Behaviour changes: Running, BJJ and other template names on the `workouts` table do not occur, and an unknown type (for example "Workout") is now the recovery neutral instead of green.
- New `test/workout_color_test.dart`: 10 categories, every alias, case and whitespace variants, unknown/null input -> recovery, unknown category with valid type -> type match, known category beats type.
- analyze clean, 978 tests pass.

# Part 5: weekly plan dialog

## Step 0
The 12 preset hex match your mockup exactly: 4 = 3DDC84 / 7CF0B0 / 08201A, 5 = F5C842 / FFD95E / 241A00, 6 = FF8A2B / FFA057 / 2A1200, 7 = E5243B / FF5468 / FFFFFF. Every other colour literal in `weekly_plan_dialog.dart`: `Colors.transparent` (barrier, two Material/Dialog backgrounds), `Colors.black` at 0.6 (the scrim `ColoredBox`), `Colors.green` (the saved-plan SnackBar). Everything else already uses `AppColors`, `cs.onSurface` or the tier's own values.

## What changed
- `CLAUDE.md` raw-hex line: now "six places", adding `weekly_plan_dialog.dart` (the 12 tier hex only) with the reason (fixed intensity ramp for the four plan tiers).
- **No code edit.** The things you asked me to move are not in this file:
  - There is no 3A2410 / 8A5A1F / F2A93B / FBE3BE banner anywhere in `lib`. The save-failed message is a plain text line already coloured `appColors.warn`, with no fill, border or icon.
  - Panel, borders, section fill, subtle text and the pip colours already use `cardBackground`, `cardBorder`, `sectionBackground`, `subtleText`, `divider` and `onSurface`.
  - No break-days row exists and 3B82F6 is not in the file. `home_screen.dart` only declares it as a `part` (no second or dead copy of the dialog).
- Left as is, for your call: the transparent barrier and backgrounds (not colours that need a token), the black 0.6 scrim (a neutral overlay), and the `Colors.green` SnackBar. The SnackBar is built by `weeklyPlanSnackBar(int)` with no context; a token needs a signature change touching `dashboard_page.dart` and the dialog test, which are outside this file.

Grep: only the 12 preset hex remain as `0xFF` literals in the file. analyze clean, 978 tests pass.

# Part 6: SnackBar and raw-hex audit

## Plan SnackBar
`weeklyPlanSnackBar(BuildContext context, int breakDays)`: background `AppColors.success`, text `readableForeground(success)` (the bar has no icon). Callers updated: `dashboard_page.dart` (one call) and `test/weekly_plan_dialog_test.dart` (harness call, plus the direct assertions now take a context from the `open` button). Nothing else changed in those files.

## Audit (read-only)
Scope: `0xFF`-style literals in `lib/` outside `widgets/avatars/`, all of `theme/`, `onboarding/onboarding_theme.dart`, `home/weekly_plan_dialog.dart`.

**Counts.** 51 lines outside the allowed places, against 125 in the P1 sweep. Of those 51, 5 are not colour literals (hash masks `0x7FFFFFFF` in `completed_workouts_section.dart:190` and `dashboard_page.dart:1064`; the `0xFF000000 |` alpha mask in `hex_color.dart:8`, `workout_schedule_card.dart:31` and `notification_service.dart:86`), so 46 are real colour lines.

**(a) Real leftovers: 7 lines**
| File:line | Hex | Colours | Nearest token |
|---|---|---|---|
| `services/notification_service.dart:188` | 1D4A35 | avatar fill behind the notification icon bitmap (no context there) | `claySurface` (same value in Emerald Ink) |
| `widgets/ai_disclosure_tag.dart:18` | 2C2C34 | background of the AI tag | `claySurfaceLight` or `cardBackground` |
| `home/streak_sort.dart:14,16,18,20` | 6FCF97, E8A56A, E3C76B, 9C8FD6 | four sort-mode colours | `success`, `warn`, `warn`, `secondaryAccent`, but see (c) |
| `home/streak_sort.dart:28` | E5837A | sort sheet failure colour | `danger` (F87171 in Emerald Ink) |

**(b) Known deferred: 38 lines**
- `data/avatar_catalog.dart`: 12 lines; `widgets/avatar_picker_screen.dart`: 6 lines (P6).
- Notification kind-colour map: `notification_service.dart:73-78` (orange EA580C, lavender A99BF5, emerald 50C878, amber FBBF24, red F87171, grey B9CFC3) and `:82` default ring 50C878. Nearest tokens in order: `streakOrange`, `secondaryAccent`, `colorScheme.primary`, `warn`, `danger`, `subtleText`.
- Coach Max 1D4ED8 to 7C3AED pairs: `friends_page_modern.dart` 1092 and 1132; `profile_view_dialog.dart` 195 and 354; `all_streaks_dialog.dart` 309 and 367; `custom_streak_selector.dart` 393 and 478; `notifications_page.dart:689`; `home_screen.dart:239`. That is 14 lines, counting the two-line pairs.
- The avatar-border colour maps are no longer in `friends_page_modern.dart` or `profile_view_dialog.dart`; both read `borderColors` in `keeper_colors.dart`, so they do not show here.

**(c) Surprising**
- `home_screen.dart:239` `_kBrandGradient` (Coach Max pair) is declared and **never used** (grep finds only the definition). Dead constant.
- `home/streak_sort.dart` carries five raw colours plus a `Colors.green[600]` SnackBar background (line 280). Its own doc comment calls them "the same exception as the weekly plan tier colours", but that exception is not in the CLAUDE.md raw-hex line. Either add the file to the allowlist or tokenise them.
- Notification kind map values are copies of Emerald Ink token values (EA580C = action, 50C878 = avatarRing, FBBF24 = warn, F87171 = danger, B9CFC3 = subtleText); on the other two skins the tokens differ, so the map is the one deferred place that does not follow skins.
- `notification_service.dart:188` is the Emerald Ink `claySurface` value hardcoded for a bitmap drawn outside the widget tree.

## Colors.white / Colors.black / palette outside lib/theme/
- `Colors.white` or `Colors.black` (including shades like `black54`): **116** uses. Top 10 files: onboarding_theme 13, friends_page_modern 11, streak_badge 9, workout_selection_modal 7, workout_celebration 7, animated_coach_max 6, workout_checkin_sheet 5, profile_view_dialog 5, coin_glyph 5, shop_page 5. (`animated_coach_max.dart` and the other avatars files are in the allowed place; they account for 10 of the 116.)
- `Colors.<palette>` (red, orange, blue, green, grey, amber and so on, with shades or indexes): **111** uses in 9 files. Top: workout_checkin_sheet 31, workout_celebration 31, dashboard_page 21, buddy_profile_sheet 20, then workout_history_sheet 2, user_avatar 2, onboarding_theme 2, workout_history_list 1, streak_sort 1.

analyze clean, 978 tests pass.

# Part 7: close-out

1. **CLAUDE.md** raw-hex line: now "seven places", adding `lib/home/streak_sort.dart` (the five sort-mode colours incl. the E5837A failure coral only), reason: a designed distinct hue set for sort modes, the same exception as the plan tiers.
2. **streak_sort.dart** `customOrderSnackBar` already took `AppColors`, so no new parameter or caller change. Saved fill is `success` (was Colors.green[600]); the label and the check icon use `readableForeground(fill)` for both outcomes (the icon was Colors.white). The failure coral is unchanged. Test updated: the saved bar now expects `AppColors.dark.success` and a label contrast above 4.5:1.
3. **ai_disclosure_tag.dart**: 2C2C34 -> `claySurface` for both tags, falling back to `AppColors.dark` where no extension is in scope (its test pumps without one). The white "AI" text on Emerald Ink claySurface 1D4A35 is about 10:1, so no text change. The corner badge's border is the card colour, so the fill is now separated from it only by that border.
4. **home_screen.dart `_kBrandGradient`: not deleted.** It is used twice in `dashboard_page.dart` (lines near 1639 and 1909; it is a `part` of home_screen). My part 6 note that it was unused was wrong, because I searched only that file's own text. Corrected here.

**Raw-hex recount** (outside avatars/, theme/, onboarding_theme.dart, weekly_plan_dialog.dart, streak_sort.dart): **45** lines, down from 51 in part 6 and 125 in P1. Of those, 5 are not colours (masks). The rest are the deferred ones: avatar_catalog 12, avatar_picker_screen 6, notification kind map 7 plus avatar fill 1, Coach Max pairs 14. Not touched, as instructed: notification_service.dart.

analyze clean, 978 tests pass.
