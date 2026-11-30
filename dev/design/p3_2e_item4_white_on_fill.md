# 3.2e item 4: white on fills, readableForeground per skin (2026-11-30)

Rule from the brief: swap `Colors.white` for `readableForeground(fill)` only where the result is white on all three skins. Result: no hit qualifies, so no code changed for item 4.

`readableForeground` was computed with `AppColors.fromAccent(AccentPalette.<skin>)` for each fill. W = white, D = near-black ink (0xFF111827). The number is the contrast of white on that fill.

## Fill results

| Fill token | Signal Blue | Lime Spark | Emerald Ink | White on all three? |
|---|---|---|---|---|
| `statusDanger` | W (4.83) | D (2.77) | D (2.77) | no |
| `statusInfo` | W (4.32) | D (2.81) | D (2.93) | no |
| `successGreen` / `statusSuccess` | D (2.54) | D (1.74) | D (2.54) | no, dark everywhere |
| `streakOrange` / `action` | D (3.56) | D (3.56) | D (3.56) | no, dark everywhere |
| `actionGradient[0]` (orange lerped to white 15 %) | D (2.99) | D (2.99) | D (2.99) | no, dark everywhere |
| `secondaryAccent` | W (5.70) | D (2.72) | D (2.72) | no |
| `claySurface` | D (1.37) | W (11.38) | W (9.75) | no |

## Hits left unchanged (file:line, fill, result Signal Blue / Lime Spark / Emerald Ink)

| File:line | What | Fill | Result |
|---|---|---|---|
| `pages/account_page.dart:387` | spinner on Delete button | `statusDanger` | W / D / D |
| `pages/account_page.dart:391` | "Delete My Account" text | `statusDanger` | W / D / D |
| `pages/notice_screens.dart:419` | button foreground | `streakOrange` | D / D / D |
| `pages/notification_settings_page.dart:462` | spinner on Save | `streakOrange` | D / D / D |
| `pages/notification_settings_page.dart:467` | "Save Settings" text | `streakOrange` | D / D / D |
| `pages/achievements_page.dart:475` | "Lv" badge text | `statusInfo` | W / D / D |
| `pages/achievements_page.dart:790` | hero badge foreground | `statusInfo` | W / D / D |
| `pages/shop_page.dart:575` | check icon on owned dot | `successGreen` | D / D / D |
| `pages/shop_page.dart:616` | "Equip" text | `successGreen` | D / D / D |
| `home/dashboard_page.dart:4023` | "Awesome!" text on CTA gradient | `actionGradient` (both stops) | D / D / D |
| `widgets/ai_disclosure_tag.dart:23` | "AI" tag text | `claySurface` | D / W / W |
| `widgets/workout_history_sheet.dart:279` | Schedule Workout button foreground | `secondaryAccent` | W / D / D |
| `widgets/friends_page_modern.dart:381` | "Remove" swipe text | `statusDanger` | W / D / D |
| `widgets/friends_page_modern.dart:740` | pending-count badge text | `statusDanger` | W / D / D |
| `widgets/friends_page_modern.dart:1799` | pending-count badge text | `streakOrange` | D / D / D |
| `widgets/friends_page_modern.dart:1932` | check icon on Accept | `successGreen` | D / D / D |
| `widgets/friends_page_modern.dart:1936` | "Accept" text | `successGreen` | D / D / D |
| `widgets/quick_schedule_sheet.dart:230` | button foreground | `successGreen` | D / D / D |
| `widgets/quick_schedule_sheet.dart:237` | spinner on button | `successGreen` | D / D / D |
| `widgets/workout_selection_modal.dart:455` | "Feeling Lucky?" text | `accentPalette.action` | D / D / D |
| `widgets/workout_selection_modal.dart:463` | caption, white at 75 % | `accentPalette.action` | D / D / D |
| `widgets/workout_selection_modal.dart:474` | "Roll!" chip fill, white at 20 % | `accentPalette.action` | D / D / D |
| `widgets/workout_selection_modal.dart:480` | "Roll!" text | `accentPalette.action` | D / D / D |
| `widgets/workout_selection_modal.dart:684` | icon on Let's Go | `accentPalette.action` | D / D / D |
| `widgets/workout_selection_modal.dart:691` | "Let's Go!" text | `accentPalette.action` | D / D / D |
| `widgets/schedule_workout_sheet.dart:265` | button foreground | `successGreen` | D / D / D |
| `widgets/schedule_workout_sheet.dart:275` | spinner on button | `successGreen` | D / D / D |
| `widgets/schedule_workout_sheet.dart:884` | check icon on selected dot | `successGreen` | D / D / D |

28 hits in scope: 0 changed, 28 left.

## Skipped because the brief says do not touch

Toast and snackbar foregrounds (`notification_settings_page.dart:154`, `dashboard_page.dart:2990, 4057`, `achievement_toast.dart:170`, `friends_page_modern.dart:426, 1576, 1647`, `quick_schedule_sheet.dart:108`, `schedule_workout_sheet.dart:129`), the whole check-in sheet, the celebration overlay, the buddy sheet and the fallback avatar.

## What this means (for the mockups, not acted on)

- Today's white text on `streakOrange` is 3.56:1 on every skin, below the 4.5:1 normal-text floor. The CTA text on orange (Save Settings, Let's Go, Roll, Awesome, the notice button) would turn dark if routed through `readableForeground`. That is a visible change on all three skins and needs an approved mockup.
- White on `successGreen` is 1.74 to 2.54:1 everywhere, white on `statusDanger` is 2.77:1 on Lime Spark and Emerald Ink, white on `secondaryAccent` is 2.72:1 on those two. These are readability problems today, not only a token swap.
- `ai_disclosure_tag.dart` is the one place where white is right on two skins (Lime Spark, Emerald Ink) and wrong on Signal Blue (white on a light clay slab, 1.37:1).
