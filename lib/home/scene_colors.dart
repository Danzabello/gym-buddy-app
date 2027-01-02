import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The raw colours of the mountain scenes of Home and Buddies and what lies on
/// them (dev/home_mountain_spec.md, dev/buddies_mountain_spec.md). Fixed: a
/// scene is a picture and is always night, on every skin.
abstract final class SceneColors {
  static const cream = Color(0xFFF8E7C9);
  static const softText = Color(0xFFD6E5DC);
  static const faintText = Color(0xFF9DB5A9);

  /// Under text that lies on the bare scene, for when both lights are on.
  static const textHalo = [
    Shadow(color: Color(0xFF050E0C), blurRadius: 4),
    Shadow(color: Color(0xFF050E0C), blurRadius: 4),
    Shadow(color: Color(0xFF050E0C), blurRadius: 8),
    Shadow(color: Color(0xFF050E0C), blurRadius: 12),
  ];

  /// The skies by the phone's clock; only they change with the hour.
  static const nightSky = [Color(0xFF050E0C), Color(0xFF0B231E), Color(0xFF1C4A40)];
  static const buddiesNight = [Color(0xFF040B12), Color(0xFF0A2430), Color(0xFF1D5560)];
  static const morningSky = [Color(0xFF0C2434), Color(0xFF1A4A5E), Color(0xFF4E8C86)];
  static const afternoonSky = [Color(0xFF0A2A36), Color(0xFF155257), Color(0xFF6E9470)];
  static const eveningSky = [Color(0xFF140F1C), Color(0xFF3A2434), Color(0xFF8C5238)];
  static const dawnSky = [
    Color(0xFF0A2422),
    Color(0xFF1B5247),
    Color(0xFF8FB58A),
    Color(0xFFFBE3A6),
  ];
  static const farRidge = Color(0xFF1B5044);
  static const trees = Color(0xFF0F332A);
  static const mist = Color(0xFF9FD8C4);
  static const nearHill = [Color(0xFF0F332A), Color(0xFF081C16), Color(0xFF050F0C)];
  static const lowHill1 = Color(0xB3164438); // 70 %
  static const lowHill2 = Color(0xFF0C2B23);
  static const lowHill3 = Color(0xFF071C16);
  static const sunCore = Color(0xFFFFF4D6);
  static const sunEdge = Color(0xFFFBE3A6);

  /// Coach Max wears no shop ring, so his light has its own colour.
  static const coachMax = Color(0xFF67E8F9);

  /// The disc behind a face, and the pill with the name.
  static const disc = [Color(0xFF245A41), Color(0xFF163828)];
  static const nameplate = Color(0xFF12392E);
  static const faintLine = Color(0x3DF8E7C9); // cream at 24 %
  static const dashedLine = Color(0x73F8E7C9); // cream at 45 %

  static const checkIn = [Color(0xFFED7130), Color(0xFFEA580C)];
  static const checkedIn = Color(0xFF10B981);
  static const onButton = Color(0xFF111827);

  /// The calendar's symbols. The flame's gradient starts at the bottom.
  static const flame = [Color(0xFFFBBF24), Color(0xFFF97316), Color(0xFFEA580C)];
  static const flameShade = Color(0x387C2D12); // 22 %
  static const flameCore = Color(0xFFFFF1CC);
  static const flameOutlineFill = Color(0x1FF8E7C9); // cream at 12 %
  static const flameFaint = Color(0x33F8E7C9); // cream at 20 %
  static const shield = [Color(0xFF2F7A66), Color(0xFF123A30)];
  static const shieldShade = Color(0x2404110D); // 14 %
  static const logBack = Color(0xFF8A7460);
  static const logFront = Color(0xFFA78D74);
  static const smoke = Color(0x8CD6E5DC); // soft text at 55 %

  /// The breaks pill, and the sheet it opens.
  static const pill = Color(0x732F7A66); // 45 %
  static const pillEdge = Color(0x80F8E7C9); // cream at 50 %
  static const sheet = Color(0xFF113229);
  static const sheetEdge = Color(0x66F8E7C9); // cream at 40 %

  /// The two boxes, and Coach Max's speech bubble over the dimmed page.
  static const inviteEdge = Color(0xFFFBBF24);
  static const bubble = Color(0xFF1B5546);
  static const veil = Color(0x80030A08); // 50 %

  /// The mountain of "Your climb".
  static const climbSky = [Color(0xFF0A2422), Color(0xFF2A6252), Color(0xFF1B5044)];
  static const climbMountain = [Color(0xFF2B6F5C), Color(0xFF0C2B23)];
  static const climbShade = Color(0x2E04110D); // 18 %
  static const climbSnow = Color(0xD9F8E7C9); // cream at 85 %
  static const climbTextShadow = Color(0xFF07140F);
  static const flag = Color(0xFFFBBF24);
  static const tent = Color(0xFF50C878);
  static const tentShade = Color(0x4D04110D); // 30 %
  static const choice = Color(0x0FF8E7C9); // cream at 6 %

  /// The tents of Buddies. A lit one has its buddy's ring colour.
  static const tentDark = Color(0xFF1F4F42);
  static const tentFold = Color(0x4704110D); // 28 %
  static const tentDoorLit = Color(0xFFFFF1CC);
  static const tentDoorDark = Color(0xFF0A211B);
  static const tentGuys = Color(0x80F8E7C9); // cream at 50 %
  static const nameDark = Color(0xFFC3D3CA);

  /// Its houses (their lit windows are the tents' door) and stars.
  static const houseLit = Color(0xFF3A6E60);
  static const houseDark = Color(0xFF1B4A3E);
  static const roofDark = Color(0xFF0E2F27);
  static const windowDark = Color(0xFF0B261F);
  static const starDim = Color(0xFF7FA39A);
  static const starLine = Color(0x99F8E7C9); // cream at 60 %

  static const glass = Color(0xFF103026);
  static const glassEdge = Color(0x29F8E7C9); // cream at 16 %
  static const glassShine = Color(0x24FFFFFF); // white at 14 %
  static const glassShadow = Color(0x47000000); // black at 28 %
}

/// The Emerald Ink set, for the parts of Home that lie on the glass: that is
/// dark on every skin, so they cannot take the skin's own ink.
final nightColors = AppColors.fromAccent(AccentPalette.emeraldInk);

/// [header] on a night scene: its level text lies there, not on the skin's page.
Widget onNightScene(BuildContext context, Widget header) => Theme(
      data: Theme.of(context).copyWith(extensions: [
        AppColors.of(context).copyWith(inkMuted: SceneColors.softText, warn: nightColors.warn),
      ]),
      child: header,
    );

/// The one switch between the two looks of the open Buddies panel: blurred
/// glass, or the same panel see-through without blur.
///
/// Off after the test of 30 Dec 2026 (Pixel 7a, 90 Hz, release build): while the
/// panel is dragged, blur put 4.1 % of frames over budget against 2.4 % without,
/// and more in every round. Scrolling the list went the other way: 0.5 % with
/// blur, 1.4 % without.
const bool kBuddiesGlass = false;

/// The panel of Buddies: midnight on every skin (dev/buddies_mountain_spec.md).
abstract final class MidnightColors {
  /// The picture behind a whole screen: Chat and Add buddies.
  static const sky = [Color(0xFF060B16), Color(0xFF14243A)];
  static const backRidge = Color(0xBF163A3E); // 75 %
  static const frontRidge = Color(0xFF0E2A2C);

  static const panel = Color(0xFF111A2B);
  static const card = Color(0xFF1C2840);
  static const text = SceneColors.cream;
  static const muted = Color(0xFFAAB9D4);
  static const line = Color(0x24F8E7C9); // cream at 14 %
  static const unread = Color(0xFF16A34A);
  static const accept = SceneColors.checkedIn;
  static const onAccept = Color(0xFF06281D);
  static const scrim = Color(0x9E000000); // black at 62 %

  /// The chat: its top and bottom bar with the line between them and the
  /// messages, the note about the 24 hours, and the ticks of a seen message.
  static const bar = Color(0xD1111A2B); // 82 %
  static const barLine = Color(0x1FF8E7C9); // cream at 12 %
  static const edge = Color(0x33F8E7C9); // cream at 20 %
  static const note = Color(0xCC1C2840); // 80 %
  static const seen = Color(0xFF34D399);

  /// The panel when it is up, its rows and the track of its tabs. The rows look
  /// solid at rest: the panel behind them is, and almost their colour.
  static const panelUp = kBuddiesGlass ? Color(0x61111A2B) : Color(0xD1111A2B); // 38 %, 82 %
  static const row = kBuddiesGlass ? Color(0x801E2B46) : Color(0xCC1C2840); // 50 %, 80 %
  static const rowMuted = kBuddiesGlass ? Color(0xFFD3DCEE) : muted;
  static const track = kBuddiesGlass ? Color(0x66060A16) : Color(0x57000000); // 40 %, 34 %
}

/// The theme of what lies on the midnight panel. Only the default ring colour
/// stays the skin's own.
ThemeData midnightTheme(BuildContext context) {
  final theme = Theme.of(context);
  return theme.copyWith(
    colorScheme: theme.colorScheme.copyWith(
      surface: MidnightColors.panel,
      onSurface: MidnightColors.text,
      primary: nightColors.avatarRing,
    ),
    extensions: [
      nightColors.copyWith(
        cardBackground: MidnightColors.card,
        cardBorder: MidnightColors.line,
        sectionBackground: MidnightColors.panel,
        subtleText: MidnightColors.muted,
        inkMuted: MidnightColors.muted,
        divider: MidnightColors.line,
        inputFill: MidnightColors.card,
        successGreen: MidnightColors.unread,
        avatarRing: AppColors.of(context).avatarRing,
      ),
    ],
  );
}
