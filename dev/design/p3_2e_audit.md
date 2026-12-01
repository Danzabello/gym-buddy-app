# Step 3.2e audit: leftover colours and emoji (read-only, 2026-11-30)

Branch `p2c-icons`, nothing changed in `lib/`. Scope: all of `lib/` except `lib/theme/`, `lib/widgets/avatars/`, `onboarding_theme.dart`, `weekly_plan_dialog.dart`, `streak_sort.dart`, `clay_die.dart`, `google_sign_in_section.dart` (128 files scanned). Comment-only mentions (`// was Colors.grey[300]`) are excluded from every count. "Expressions" counts each `Colors.x` token, so one line can hold several.

## 1. Totals

| Category | Expressions | Lines | Files |
|---|---|---|---|
| Palette colours (`Colors.red/green/orange/blue/amber/grey/yellow/purple/pink/deepOrange`, shades and `[n]`) | 102 | 84 | 5 |
| White (`white` 60, `white54` 1) | 61 | | |
| Black (`black` 13, `black54` 2, `black87` 2) | 17 | | |
| White/black total | 78 | 78 | 24 |
| `Color(0xFFFFFFFF)` / `Color(0xFF000000)` literals | 0 | | |
| Emoji or emoji-like glyphs in UI strings (section 4) | 20 literals | | 8 |
| Emoji rendered from data (templates, team emoji, workout emoji) | 9 render sites | | 5 |

Not counted: three `Color(0xFF000000 | rgb)` calls (`utils/hex_color.dart:8`, `notification_service.dart:86`, `workout_schedule_card.dart:31`) are alpha masks that parse a hex string, not black literals.

Top 15 files (palette + white/black + emoji literals):

| # | File | Palette | W/B | Emoji | Total |
|---|---|---|---|---|---|
| 1 | `widgets/workout_celebration.dart` | 31 | 7 | 6 | 44 |
| 2 | `widgets/workout_checkin_sheet.dart` | 31 | 5 | 2 | 38 |
| 3 | `home/dashboard_page.dart` | 21 | 4 | 3 | 28 |
| 4 | `widgets/buddy_profile_sheet.dart` | 17 | 1 | 0 | 18 |
| 5 | `widgets/friends_page_modern.dart` | 0 | 8 | 2 | 10 |
| 6 | `widgets/streak_badge.dart` | 0 | 9 | 0 | 9 |
| 7 | `widgets/workout_selection_modal.dart` | 0 | 8 | 0 | 8 |
| 8 | `widgets/coin_glyph.dart` | 0 | 5 | 0 | 5 |
| 9 | `pages/shop_page.dart` | 0 | 5 | 0 | 5 |
| 10 | `widgets/schedule_workout_sheet.dart` | 0 | 4 | 0 | 4 |
| 11 | `widgets/profile_view_dialog.dart` | 0 | 0 | 3 | 3 |
| 12 | `widgets/quick_schedule_sheet.dart` | 0 | 3 | 0 | 3 |
| 13 | `pages/notification_settings_page.dart` | 0 | 3 | 0 | 3 |
| 14 | `services/` (4 files, emoji fallbacks) | 0 | 0 | 4 | 4 |
| 15 | `widgets/user_avatar.dart` | 2 | 0 | 0 | 2 |

Tied at 2: `achievements_page`, `account_page`, `streak_complete_sheet`, `workout_history_sheet`.

## 2. Palette hits (102 expressions, 5 files)

### `home/dashboard_page.dart` (21)
| Line | Expression | Use |
|---|---|---|
| 2782, 2833, 3004, 3445 | `backgroundColor: Colors.orange` | SnackBar background, warning/info toast (break day, already checked in) |
| 2997 | `backgroundColor: Colors.blue[700]` | SnackBar background, "break day taken" toast |
| 4062 | `backgroundColor: Colors.blue` | SnackBar background, sync result toast |
| 4160 | `Colors.orange[700] : Colors.grey[700]` | SnackBar background, favourite on/off toast |
| 3977 | `color: Colors.orange[700]` | Large number text in a dialog |
| 3621-3622 | `Colors.green, blue, pink, orange, purple, yellow` | Confetti colours (list 1) |
| 3637-3638 | same six | Confetti colours (list 2) |

### `widgets/workout_checkin_sheet.dart` (31)
| Line | Expression | Use |
|---|---|---|
| 384 | `Colors.grey.shade300` | Drag handle |
| 395-396 | `Colors.green[400]!, [600]!` / `Colors.orange[400]!, [600]!` | Header pill gradient (goal reached / in progress) |
| 401 | `(green : orange).withValues(alpha: .3)` | Header pill shadow |
| 449 | `Colors.grey[50]` | Timer card background |
| 453-454 | `green.withValues(.3)` / `grey.withValues(.2)` | Timer card border |
| 465 | `green[700] : grey[800]` | Timer text |
| 478 | `Colors.grey[200]` | Progress bar track |
| 480 | `green[500]! : orange[500]!` | Progress bar fill |
| 492 | `green[700] : grey[600]` | Progress caption text |
| 508 | `green[50] : blue[50]` | Info box background |
| 512-513 | `green/blue.withValues(.2)` | Info box border |
| 547-548 | `green[900] : blue[900]` | Info box text |
| 564 | `grey[500]` | Info icon tint |
| 571 | `grey[600]` | Hint text |
| 588 | `green[600] : grey[400]` | Finish button fill |
| 595 | `green.withValues(.4)` | Finish button shadow |
| 596-597 | `grey[300]` / `grey[600]` | Finish button disabled fill / text |
| 642 | `grey[500]` | Footer text |

### `widgets/buddy_profile_sheet.dart` (17)
| Line | Expression | Use |
|---|---|---|
| 101 | `Colors.blue[600]` | Edit icon tint |
| 112, 131 | `Colors.grey[600]`, `[500]` | Helper text |
| 139 | `foregroundColor: Colors.red` | Destructive text button (remove nickname) |
| 149 | `backgroundColor: Colors.blue[600]` | Save button fill |
| 178 | `backgroundColor: Colors.grey` | SnackBar ("Nickname removed") |
| 193 | `backgroundColor: Colors.green[600]` | SnackBar (saved) |
| 202 | `backgroundColor: Colors.red` | SnackBar (save failed) |
| 250 | `[Colors.orange[400]!, Colors.deepOrange[400]!]` | Avatar header gradient |
| 276 | `Colors.blue[600]` | Nickname text |
| 289, 292, 295 | `orange[700]`, `amber[700]`, `blue[700]` | Stat icon tints (streak, trophies, workouts) |
| 324, 335, 352 | `blue[600]`, `purple[600]`, `green[600]` | Info row icon tints |

### `widgets/workout_celebration.dart` (31)
| Line | Expression | Use |
|---|---|---|
| 169-174 | `green, blue, pink, orange, purple, yellow` | Confetti colours |
| 191-196 | `red, blue, green, yellow, purple, orange` | Confetti colours |
| 213-219 | `green, blue, pink, orange, purple, red, yellow` | Confetti colours |
| 252 / 255 | `amber.shade50` / `Colors.amber` | Trophy disc fill / border |
| 284 | `grey.shade600` | Secondary text |
| 298-299 | `green.shade400, shade600` | Button gradient |
| 343 | `Colors.blue` | Icon tint |
| 350 | `grey.shade700` | Text |
| 366 / 369 | `orange.shade50` / `orange.shade200` | Tip box fill / border |
| 378, 385 | `orange.shade700` | Tip box icon / text |
| 400 | `grey.shade400` | "Tap anywhere to continue" text |

### `widgets/user_avatar.dart` (2)
| 62 | `Colors.blue[50]` | Fallback avatar circle fill |
| 64 | `Colors.blue[200]!` | Fallback avatar circle border |

## 3. White and black hits (78 expressions)

### A. Foreground on a filled button, badge, toast or gradient (white)
`account_page.dart:387` spinner, `:391` "Delete My Account" text; `notice_screens.dart:419` button fg (on streakOrange); `notification_settings_page.dart:154` toast icon, `:462` spinner, `:467` text; `achievements_page.dart:475` badge text, `:790` Lv badge fg (on statusInfo); `shop_page.dart:575` check icon, `:616` "Equip" text; `dashboard_page.dart:2990` toast icon, `:4023` "Awesome!" text, `:4057` sync toast icon; `ai_disclosure_tag.dart:23` tag text (on claySurface); `workout_checkin_sheet.dart:368, 424, 433 (alpha .9), 589, 605`; `achievement_toast.dart:170` toast text; `workout_history_sheet.dart:279` button fg; `buddy_profile_sheet.dart:150` button fg; `friends_page_modern.dart:381` "Remove" (swipe), `:426` spinner, `:740` and `:1799` pending-count badge, `:1576` and `:1647` toast icons, `:1932` check icon, `:1936` "Accept"; `quick_schedule_sheet.dart:108` toast icon, `:230` button fg, `:237` spinner; `workout_selection_modal.dart:318` button fg (on streakOrange), `:455` and `:463 (alpha .75)` and `:474 (alpha .2)` and `:480` "Feeling Lucky?" banner text and chip, `:684` icon, `:691` text; `schedule_workout_sheet.dart:129` toast icon, `:265` button fg, `:275` spinner, `:884` check icon; `workout_celebration.dart:310, 319 (white54), 325` text on gradient.

### B. Shadows (black with low alpha)
`shop_page.dart:544` (.05), `:582` (.05); `menu_card.dart:41` (.04); `workout_history_sheet.dart:306` (.03); `workout_calendar.dart:81` (.05); `workout_history_list.dart:171` (.05); `workout_selection_modal.dart:791` (.03); `streak_complete_sheet.dart:62` (.12); `workout_celebration.dart:238` (.3).

### C. Scrim
`workout_celebration.dart:154` `Colors.black54`, full-screen overlay behind the celebration card.

### D. Surface and text of the celebration card
`workout_celebration.dart:234` `color: Colors.white` (card background), `:274` `Colors.black87` (title text).

### E. Colour maths (white/black as lerp anchors or luminance pick)
`dashboard_page.dart:847` `Color.lerp(base, white, .15)` (gradient top); `streak_badge.dart:177` `lerp(base, white, .22)`, `:178` `lerp(base, black, .22)`, `:181-182` `black87 : white` (label colour picked by luminance); `coin_glyph.dart:52-54` `lerp(warn, black, .34 / .16)` and `lerp(warn, white, .58)` (coin rim, shade, highlight); `streak_complete_sheet.dart:94` `lerp(success, black, .2)`; `workout_schedule_card.dart:615` `lerp(subtleText, white, wipe)` (text wipe animation); `onboarding_step_notify.dart:278` `lerp(gold, white, .55)`.

### F. Drawn or decorative art
`streak_badge.dart:200, 360` white ring borders (`size * .07`, `.15`), `:364` white check icon, `:375` white dots, `:422` `black54` stroke; `coin_glyph.dart:93` white alpha .45, `:110` white alpha (coin shine); `shop_page.dart:174` white alpha .5 ring around a colour swatch preview.

## 4. Emoji

Kept by agreement and not listed: `avatar_catalog.dart`, avatar picker, wardrobe, `avatar_unlock_tree_screen.dart`, `user_avatar.dart` `avatarEmoji`, shop item previews (`shop_page.dart:178`).

### 4a. Emoji and text glyphs in UI strings (20)
| File:line | Expression | Use |
|---|---|---|
| `workout_celebration.dart:140` | `"Beast Mode! 🦁"` | Celebration headline (>= 90 min) |
| `:141` | `"Incredible! 💪"` | Celebration headline |
| `:142` | `"Awesome Work! 🔥"` | Celebration headline |
| `:143` | `"Great Job! ⭐"` | Celebration headline |
| `:144` | `"Nice Work! 👏"` | Celebration headline |
| `:261` | `'🏆'` size 50 | Trophy inside amber disc, celebration card |
| `workout_checkin_sheet.dart:412` | `widget.workoutEmoji ?? '💪'` | Header pill emoji, size 28; value is schedule data, fallback is a literal |
| `:429` | `'✓ Goal reached!'` | Header pill subtitle (text glyph, not a pictograph) |
| `friends_page_modern.dart:446` | `'💪 Join me on Gym Buddy! ...'` | Outgoing share text, goes to other apps |
| `:529` | `'✓ Checked in'` | Status text (text glyph) |
| `profile_view_dialog.dart:281` | `icon: '📅'` | Stat tile icon |
| `:293` | `icon: '💪'` | Stat tile icon |
| `:418` | `streak['team_emoji'] ?? '💪'` | Team emoji fallback (rendered at `:443`) |
| `dashboard_page.dart:3480, 3485` | `activeSession['workout_emoji'] ?? '💪'` | Fallback passed into the check-in sheet |
| `:3562` | `'workout_emoji': '💪'` | Written into the DB for a quick-start session |
| `workout_history_service.dart:33, 83` | `?? '💪'` | Template and history workout emoji fallback |
| `team_streak_service.dart:291` | `teamData['team_emoji'] ?? '🔥'` | Team emoji fallback |
| `coin_service.dart:326` | `map['emoji'] ?? '⭐'` | Coin transaction emoji fallback; no reader of this field found in UI (see unsure) |

### 4b. Emoji rendered from data (no literal in the code, shows whatever the DB holds)
`workout_selection_modal.dart:170, 582, 817` (`template.emoji`, templates from the `workout_templates` data); `workout_history_list.dart:189` (`workout.workoutEmoji`); `workout_calendar.dart:255` (`day.statusEmoji`), `:373` (`workout.workoutEmoji`); `profile_view_dialog.dart:443` (team emoji); `menu_card.dart:72` (`item.emoji`, no caller passes one that I found); team emoji passed into the streak widgets from `dashboard_page.dart:718` and `all_streaks_dialog.dart:126` (render site not traced).
The check-in sheet header emoji (line 412) is the same kind: `widget.workoutEmoji`, set from `selectedTemplate!.emoji` at `dashboard_page.dart:4233, 4240` or from the active session row.

### 4c. Looked like emoji, are not shown to users
- 181 `debugLog`/`print` lines carry emoji (`home_screen.dart`, `main.dart`, services). Not UI.
- ~100 comment lines carry a checkmark or lock glyph. Not UI.
- `coach_tips.dart`: 50 `'emoji'` fields, but `dashboard_page.dart:1656, 1671` read only `tip['category']` and `tip['tip']`. Dead data today.
- Arrows `→` in `notification_settings_page.dart:434` (quiet hours), `dashboard_page.dart:2469` ("Nudge →"), `custom_streak_selector.dart:232` (hint). Typography, not emoji.
- `coin_history_page.dart:13` is a regex that strips emoji from stored coin descriptions, so the DB descriptions contain emoji and the app already hides them.

## 5. Proposed token mappings

"Look change" = the screen looks different on all three skins, not just the same colour moved to a token.

| Group | Hits | Token | Look change? |
|---|---|---|---|
| G1 Toast backgrounds: orange | dashboard 2782, 2833, 3004, 3445; 4160 (on) | `warn` | Yes: orange (500/700) becomes the skin's `warn`, text colour from `readableForeground(warn)` |
| G2 Toast backgrounds: blue | dashboard 2997, 4062 | `info` | Yes |
| G3 Toast backgrounds: green, red, grey | buddy_profile 193, 202, 178; dashboard 4160 (off) | `success`, `danger`, `inkMuted` (or `subtleText`) | Yes |
| G4 Toast and button foreground white | section 3A (about 45 hits) | `readableForeground(<fill>)` | Pure swap on dark fills. Yes where the fill is light on a skin (Lime Spark): white text becomes dark text. Needs checking per fill |
| G5 Check-in sheet state colours | checkin 395-396, 401, 453, 465, 480, 492, 512, 547, 588, 595 (green) and 395-396, 401, 480 (orange) | green to `success`, orange to `warn` (in progress), blue to `info`; 400/600 gradient pair via `tint`/darken of the role | Yes: the shade ramps (400 to 900) disappear |
| G6 Check-in sheet light surfaces | checkin 449 (grey50), 478 (grey200), 508 (green50/blue50), 596 (grey300) | `sectionBackground`, `inputFill`, `tint(success)`, `tint(info)` | Yes, these are light-theme-only values today |
| G7 Check-in sheet greys | checkin 384, 454, 564, 571, 597, 642, 588 (disabled) | `divider`, `cardBorder`, `subtleText` | Yes on dark skins (grey 500/600 text on dark) |
| G8 Buddy sheet blues | buddy 101, 149, 276, 324 | `info` (or `action` if it is a primary action) | Yes |
| G9 Buddy sheet accent icons | buddy 289 orange, 292 amber, 295 blue, 335 purple, 352 green | `streakOrange`, `warn`, `info`, `secondaryAccent`, `success` | Yes |
| G10 Buddy sheet header gradient | buddy 250 | `streakOrange` solid or a two-step from it | Yes. Also conflicts with "warm/orange is for the primary CTA only": owner call |
| G11 Buddy sheet red and grey text | buddy 139, 112, 131 | `danger`, `subtleText` | Yes |
| G12 Fallback avatar circle | user_avatar 62, 64 | `tint(info)` plus `info`, or `sectionBackground` plus `cardBorder` | Yes |
| G13 Confetti | dashboard 3621-3638, celebration 169-219 | NEW `confetti` list token (6 hues), or derive from `success, info, warn, danger, secondaryAccent, gold` | Yes, if derived. No, if the new token keeps today's six hues |
| G14 Celebration card | celebration 234 (white), 274 (black87), 252/255, 284, 298-299, 343, 350, 366-385, 400 | `cardBackground`, `onSurface`, `tint(warn)`/`warn`, `subtleText`, `success`, `info`, `tint(warn)` | Yes: the card is white on every skin today |
| G15 Shadows | section 3B (9 hits) | NEW `shadowSoft` (black at 3 to 12 % alpha), or reuse `clayShadowDark` | Black to `shadowSoft` at same alpha: no change. To `clayShadowDark`: yes |
| G16 Scrim | celebration 154 | `colorScheme.scrim.withValues(alpha: .54)` | No |
| G17 Colour maths anchors | section 3E (11 hits) | Keep `Colors.white/black` as lerp anchors, or add a `lighten/darken(base, t)` helper (no new colour token) | No |
| G18 Streak badge art | streak_badge 200, 360, 364, 375, 422, 181-182 | Label pick: `readableForeground(fill)`. Ring, dots, stroke: art, allow-list candidate | Label: maybe on light fills. Art: no |
| G19 Coin shine | coin_glyph 93, 110 | Art, allow-list candidate (like `clay_die.dart`) | No |
| G20 Swatch ring | shop_page 174 | Art on a preview, allow-list candidate | No |

## 6. Mockup first versus pure swap

Needs a mockup (visible change, owner approval before any UI code, per CLAUDE.md):
1. Workout check-in sheet (G5, G6, G7). The biggest one: goal-reached versus in-progress states on every skin. Done 2026-12-01 by the redesign on `p2e-checkin-redesign` (tokens only, new `shadowSoft24`; see `p3_2e_checkin_redesign.md`).
2. Workout celebration overlay (G13, G14, G16, plus the emoji in 4a). White card, confetti, gradient button and tip box all change.
3. Buddy profile sheet (G8 to G11), including the orange header gradient against the CTA-only rule.
4. Snackbars and toasts (G1 to G3, G4 on toasts): one shared status-toast mockup covers dashboard, buddy sheet, friends page, schedule sheets and notification settings.
5. Fallback avatar circle (G12), small.
6. Foreground-on-fill (G4) on Lime Spark only: show one white-versus-dark button check.
7. Emoji replacements in 4a (celebration headlines and trophy, profile stat tiles, check-in header and checkmarks): need an icon choice. Share text at `friends_page_modern.dart:446` leaves the app, so it needs an owner copy decision, not a mockup.

Pure swaps, no visible change (can go without a mockup):
- G16 scrim; G15 shadows if the new token keeps the same black and alpha; G17 lerp anchors (leave as is); G13 confetti if the new token keeps today's six hues.
- G4 white-on-dark-fill where the fill is `streakOrange`, `danger`, `statusInfo`: `notice_screens:419`, `workout_selection_modal:318`, `achievements_page:790`, `account_page:387/391`, `friends_page_modern:381` (should resolve to white on all three skins, verify with `readableForeground`).
- Allow-list candidates (no token, add to CLAUDE.md raw-colour places if the owner agrees): G18 ring/dots/stroke, G19, G20.

## 7. Unsure

- **G4 on Lime Spark.** I did not compute `readableForeground` for each fill on each skin. If any fill is light there, white-to-token is a visible change.
- **Dark-only branch.** `style/dark-only` was merged, so the light-only values (grey50, green50, blue50, grey200) may already look wrong. I did not render them.
- **Orange rule.** Warn-orange toasts (G1) and the warn-orange check-in progress state follow the semantic `warn`, not the primary-CTA orange. Whether that satisfies "orange is for the primary CTA only" is an owner call.
- **`coin_service.dart:326`.** I found no UI reader of the coin transaction `emoji` field; it may be dead, in which case delete the fallback instead of mapping it.
- **`menu_card.dart:72`.** The `emoji` option has no caller that passes one, so it may be dead.
- **Team emoji render site.** `teamEmoji` goes into streak widgets from `dashboard_page.dart:718` and `all_streaks_dialog.dart:126`; I did not trace which widget draws it, so there may be render sites missing from 4b.
- **Data-driven emoji.** 4b shows what the DB holds. If templates and team emoji should stop showing emoji, that is a data and product decision, and the workout-type icon mapping would be new.
- **`✓` glyph.** I counted the two `✓` strings as emoji-like text. If you do not, the emoji count drops from 20 to 18.
- **Regex coverage.** Colours matched `Colors.<palette name>` and `Color(0x...)`. I did not search for `Color.fromRGBO/fromARGB` or colours built from `Colors.<x>.value`; a spot check found none outside the three alpha-mask lines.
