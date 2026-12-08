import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/level_service.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';

LevelInfo _lv6() => LevelInfo(
      level: 6,
      title: 'T',
      currentXp: 210,
      xpForThisLevel: 0,
      xpForNextLevel: 650,
      xpIntoCurrentLevel: 210,
      xpNeededForNext: 440,
      progressPercent: 210 / 650,
    );

Widget _app(Widget body) => MaterialApp(
      theme: ThemeData(extensions: [AppColors.fromAccent(AccentPalette.emeraldInk)]),
      home: Scaffold(body: body),
    );

void main() {
  testWidgets('the header shows the shared numbers, a hidden heading and the taps', (t) async {
    final motion = HeaderMotion(const TestVSync())..init(_lv6(), 1234, sweep: false);
    final avatar = ValueNotifier<String?>('lion');
    var profile = 0, coins = 0, action = 0;
    await t.pumpWidget(_app(AppHeaderScope(
      motion: motion,
      avatarId: avatar,
      onAvatarTap: () => profile++,
      onCoinsTap: () => coins++,
      child: AppHeader(title: 'Shop', actions: [
        HeaderCircleButton(icon: Icons.inventory_2_outlined, tooltip: 'Show owned items', onTap: () => action++),
      ]),
    )));

    expect(find.text('1234'), findsOneWidget);
    expect(find.text('LV 6'), findsOneWidget);
    expect(find.text('LV 7'), findsOneWidget);
    expect(find.text(' · 210/650 XP'), findsOneWidget);
    expect(find.text('Shop'), findsNothing, reason: 'the title is never drawn');
    expect(t.getSemantics(find.bySemanticsLabel('Shop')),
        isSemantics(label: 'Shop', isHeader: true));

    // Where Home drew them before the 48 px tap areas: nothing moved.
    expect(t.getRect(find.byType(ClipOval)), const Rect.fromLTRB(23, 18, 55, 50));
    expect(t.getRect(find.text('1234')), const Rect.fromLTRB(105, 24, 162, 44));
    expect(t.getRect(find.text('LV 6')), const Rect.fromLTRB(20, 78, 65, 94));
    for (final label in ['Profile', 'Coins 1234. Opens coin history']) {
      final size = t.getSemantics(find.bySemanticsLabel(label)).rect.size;
      expect(size.width >= 48 && size.height >= 48, isTrue, reason: '$label tap area is $size');
    }
    await t.tap(find.bySemanticsLabel('Profile'));
    await t.tap(find.bySemanticsLabel('Coins 1234. Opens coin history'));
    await t.tap(find.bySemanticsLabel('Show owned items'));
    expect((profile, coins, action), (1, 1, 1));

    motion.dispose();
    avatar.dispose();
  });

  testWidgets('a page pumped without the shell gets the heading and its actions only', (t) async {
    await t.pumpWidget(_app(AppHeader(title: 'Schedule', actions: [
      HeaderCircleButton(icon: Icons.edit_calendar_rounded, tooltip: 'Plan workout', onTap: () {}),
    ])));
    expect(find.bySemanticsLabel('Plan workout'), findsOneWidget);
    expect(find.textContaining('LV'), findsNothing);
    expect(find.bySemanticsLabel('Profile'), findsNothing);
  });
}
