# p2e-e9: buddy sheet, small leftovers, clay toast (2026-12-06)

Branch `p2e-e9`, cut from `p2e-streak-push` (7136129) so it carries the streak work it sits on. Not pushed. Boards: P2 mockups artifact, `Buddy_Profile_Sheet` and `Leftovers_Small`.

## Commits

| Commit | What |
|---|---|
| e68683b | Buddy profile sheet (B + C), `showClayToast`, fallback avatar circle (leftover 1), sheet tests, `dev/design/palette_audit.py` |
| 8ba68f0 | "1 days" fix: the next-milestone card builds its three day counts with `daysLabel` |
| f519af3 | Leftovers 2 to 5, and every snackbar on the friends page and the All Streaks dialog moved to `showClayToast` |
| 786e1e8 | The Coach Max check-in banner draws the robot circle instead of the lion |

## 1. Buddy profile sheet (`lib/widgets/buddy_profile_sheet.dart`)

- Sheet on `clayBg` with a `claySurfaceLight` top edge and handle.
- Avatar 108 ring, 3 px in the buddy's ring colour with a 22 px glow at 33 %, inner `cardBackground`. New param `buddyRingColor` (null falls back to `colorScheme.primary`). Home passes `_memberRingColors[buddy.userId]`. Key `buddyRing`.
- Flame badge: `StreakBadge.flame(size: 34)` at right -14, bottom -12, only when `currentStreak > 0`. Key `buddyFlame`.
- Name 23 w900 cream, @username 14.5 w800 `info`, "Buddy since Mon yyyy" 11.5 `subtleText` only when `memberSince` is non-null (key `buddySince`).
- Two tiles: Best streak (`emoji_events_rounded`, primary) and Workouts (`fitness_center_rounded`, info); `cardBackground`, `claySurface` border, radius 14.
- Actions in one `cardBackground` list (radius 16, `clayBg` dividers), 36 px `clayBg` chip with the icon in primary, chevron in `claySurfaceLight`. Copy from the board: "Set a nickname / Only you see it", "Workout history / Everything you have done together", "Schedule a workout".
- Nickname dialog: blue, grey, red and white replaced with primary, `subtleText`, `danger` and the theme button.

Not built:
- **Message row:** the board's fourth action, Message, is not in the code, because messaging is a stub ("coming soon").
- **Buddy since data:** Home has no join date to pass, so "Buddy since" stays hidden until a source exists.

## 2. Leftovers (Leftovers_Small)

1. **Fallback avatar** (`user_avatar.dart`): `claySurface` circle with a 2 px `claySurfaceLight` border. A new optional `name` shows its first letter (cream w900) when the avatar id is not in the catalogue, instead of the lion. Without a name it still falls back to the lion emoji.
2. **Profile dialog tiles:** `event_rounded` (primary) and `fitness_center_rounded` (info) replace the two emoji, on `clayBg` with a `claySurface` border. `QuietCloseButton` takes the board's `claySurfaceLight` border and w800. Its only users are the profile and All Streaks dialogs.
3. **Tray number** (All Streaks row): cream instead of `warn` orange. A completed day keeps the success green, which the board did not cover.
4. **Nudge button:** ready is `streakOrange` at 14 % with a 55 % border and a filled bell; sending shows a `streakOrange` spinner; nudged is primary at 12 % with a 45 % border and a filled `check_circle`. Size stays 36, radius 12.
5. **Message a buddy bar:** `cardBackground`, cream title (18 w900), `clayBg` bottom edge, no scroll tint.

## 3. Clay toast (`lib/widgets/status_toast.dart`)

`showClayToast(context, kind, message, {icon, busy, duration, action})` has the same signature as `showStatusToast`:
- `claySurface` fill, `claySurfaceLight` border, radius 12, padding 16 x 13.
- Cream 14 w700 text.
- A 20 px leading icon whose colour carries the outcome: success is primary (`check_circle`), danger is `danger` (`error`), warn is `warn`, info is `info`, neutral is `subtleText` with no default icon.

Used by:
- **Buddy sheet:** "Nickname removed" (backspace), the "Nickname set to" message, and "Could not save the nickname. Try again."
- **Friends page:** all of its snackbars (nudge results, remove, invite link, chat stub, friend-request results, buddy added).
- **All Streaks:** the rename toasts. The failure toast now reads "Could not rename the streak. Try again."

The profile dialog shows no snackbars. Home's other toasts keep `showStatusToast`; they are not on these boards.

## 4. Separate fixes

- **Banner:** for Coach Max (`isCoachMax`) the banner draws `coachMaxCircleDecoration` + `coachMaxRingDecoration` + `AnimatedCoachMax(size: 40, animate: false)`, as the All Streaks row does. Other buddies pass their name, so a missing avatar shows the initial. The push overlay toast has no avatar, so no other path needed it.
- **Plural:** the "X days and counting", "Name · N days" and "N days to go" strings now use `daysLabel`. No other place in `lib/` builds "N days" by hand.

## Palette audit (`python3 dev/design/palette_audit.py`, method of `dev/design/p3_2e_audit.md`)

| | Palette | White/black | Hex literal | Emoji glyphs |
|---|---|---|---|---|
| Before (7136129) | 19 | 24 | 38 | 204 |
| After (786e1e8) | 0 | 23 | 38 | 202 |

- Palette 19 to 0: buddy sheet 17, user avatar 2.
- White/black 24 to 23: the sheet's Save button.
- Emoji 204 to 202: the two profile dialog emoji. Most of the remaining emoji are debug-log glyphs in `services/`.
- Across the seven files this work touched, the only hit left is `✓ Checked in` on the friends list. It is a status label, not on these boards, and was in the baseline.

## Tests

- `test/buddy_profile_sheet_test.dart`:
  - streak 0: no flame, two tiles, the initial shown instead of the lion;
  - streak above 0: the flame shows the number, and the ring is the buddy's colour;
  - `memberSince` null: no "Buddy since" line.
- `avatar_art_test.dart` and `profile_helpers_test.dart` now mount the app theme, since `UserAvatar` reads `AppColors`. One shared theme instance avoids an `AnimatedTheme` ticker between pumps.
- `flutter analyze`: no issues. `flutter test`: 1156 passed.

## Device check (owner)

Not looked at on a phone:
- the buddy sheet from a Home avatar tap (ring colour, flame);
- a nudge from Friends;
- the Message a buddy screen;
- a Coach Max check-in banner on Home.

## Home background doodles (P2 Home_Background, Final)

**Step 0:**
- Home (`DashboardPage`) paints a flat `palette.background` from its own `Scaffold`, inside `HomeShell`'s `Scaffold` (`extendBody: true`). Its body therefore fills the screen, down under the floating nav bar.
- The layer is the bottom child of a `Stack(fit: StackFit.expand)` in that body, under the unchanged `SafeArea` column. The cards, Coach Max, the bears and the nav bar paint over it.
- The other tabs are separate pages and do not get it.

**Build** (`lib/home/home_doodles.dart`):
- **Layer:** `HomeDoodles` = `IgnorePointer` > `RepaintBoundary` > `CustomPaint(HomeDoodlePainter)`. It is paths only, with no assets. It repaints only when the info token changes, and it is static, so Remove animations needs nothing.
- **Positions:** `kHomeDoodles` is one const list of (shape, x, y, size, rotation). It holds the 14 doodles from the Final board, with centres as fractions of its 340 x 756 phone, sizes 28 to 34 and rotations of ±6 to ±12 degrees.
- **Shapes:** the five shapes are the board's symbols, drawn in a 64 x 64 box with a 2.4 stroke. The softer inner strokes keep the board's 0.5 / 0.55 / 0.6 alpha.
- **Colour:** `AppColors.info` at `kHomeDoodleStrength = 0.16`, the one strength constant. It follows every skin: Signal Blue (light) uses its own info, 0B84A5.
- **Not built:** the board's `feTurbulence` wobble filter (about a 1 px displacement at this size). The lines are clean instead. It can be added later as a seeded jitter on the paths if the phone shows they look too neat.

**Checks:**
- `test/home_doodles_test.dart`:
  - the list has 14 entries using all five shapes, sizes 26 to 36, and a fixed tilt;
  - the top-right corner and the band above the nav bar stay clear;
  - the layer renders without throwing at 320 x 568 and 1024 x 1366 with 3x text, on Emerald Ink and on Signal Blue (light);
  - the ink is the skin's info token, and the layer sits behind a RepaintBoundary;
  - an empty canvas is a no-op.
- The palette audit is unchanged (0 / 23 / 38 / 202).
- `flutter analyze` is clean, and `flutter test` passed 1162.
- No test renders the whole Home page, because it needs Supabase. The look on a phone is the owner's check.
