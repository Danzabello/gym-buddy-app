import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/level_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/schedule_workout_sheet.dart';
import 'package:provider/provider.dart';

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

/// The two parts Home shares with Buddies that overflowed at very large text.
/// That nothing changed at normal size is in home_unchanged_test.dart.
void main() {
  setUpAll(() async {
    await FakeSupabaseInstance.init('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    await loadRoboto();
  });
  setUp(() => FakeSupabaseInstance.reply = (_) => []);

  Future<void> pump(WidgetTester t, Widget page, {required double width, double text = 1, bool bold = false}) async {
    t.view.physicalSize = Size(width, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), boldText: bold),
          child: child!,
        ),
        home: page,
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));
  }

  const buttons = [
    HeaderCircleButton(icon: Icons.search, tooltip: 'Search buddies'),
    HeaderCircleButton(icon: Icons.person_add_outlined, tooltip: 'Add buddies & requests'),
  ];

  for (final width in [360.0, 376.0]) {
    for (final bold in [false, true]) {
      testWidgets('the header, $width wide${bold ? ', bold' : ''}: fits at every text size', (t) async {
        for (final (level, into, of, coins) in [(7, 30, 100, 120), (27, 3000, 5000, 99999)]) {
          final motion = HeaderMotion(const TestVSync())
            ..init(
                LevelInfo(
                    level: level, title: 'T', currentXp: into, xpForThisLevel: 0, xpForNextLevel: of, //
                    xpIntoCurrentLevel: into, xpNeededForNext: of - into, progressPercent: into / of),
                coins, sweep: false);
          var tapped = 0;
          for (final text in [1.0, 1.3, 2.0, 2.5, 3.0, 3.2]) {
            await pump(
              t,
              AppHeaderScope(
                motion: motion,
                avatarId: ValueNotifier(null),
                onAvatarTap: () {},
                onCoinsTap: () => tapped++,
                child: const Scaffold(body: Column(children: [AppHeader(title: 'x', actions: buttons)])),
              ),
              width: width,
              text: text,
              bold: bold,
            );
            final why = 'level $level, text x$text';
            expect(t.takeException(), isNull, reason: why);
            // The actions keep their place, and everything can be tapped.
            expect(t.getRect(find.byTooltip('Add buddies & requests')).right, width - 20, reason: why);
            final coin = find.bySemanticsLabel(RegExp('^Coins $coins. Opens'));
            expect(t.getSize(coin).height, 48, reason: why);
            expect(t.getRect(coin).left, 68, reason: why);
            final now = t.getRect(find.text('LV $level')), next = t.getRect(find.text('LV ${level + 1}'));
            expect(now.left, moreOrLessEquals(20), reason: why);
            expect(next.right, moreOrLessEquals(width - 20), reason: why);
            expect(t.getRect(find.text(' · $into/$of XP')).right, lessThan(next.left), reason: why);
            await t.tapAt(t.getCenter(coin));
          }
          expect(tapped, 6);
          await t.pumpWidget(const SizedBox());
          motion.dispose();
        }
      });
    }

    for (final bold in [false, true]) {
      testWidgets('the schedule sheet, $width wide${bold ? ', bold' : ''}: fits at every text size', (t) async {
        // The time as the picker gives it: the widest there is.
        for (final text in [1.0, 1.3, 1.5, 2.0, 3.2]) {
          await pump(
            t,
            Scaffold(
                body: ScheduleWorkoutSheet(
                    key: UniqueKey(), preSelectedBuddyId: 'x', preSelectedBuddyName: 'Montgomery Featherstone')),
            width: width,
            text: text,
            bold: bold,
          );
          expect(t.takeException(), isNull, reason: 'x$text');
          final sheet = t.state(find.byType(ScheduleWorkoutSheet));
          for (final (word, box) in [('Date', Icons.calendar_today), ('Time', Icons.access_time)]) {
            final icon = find.byIcon(box).last;
            final outer = t.getRect(find.ancestor(of: icon, matching: find.byType(Container)).first);
            for (final e in find.descendant(of: find.ancestor(of: find.text(word), matching: find.byType(Container)).first, matching: find.byType(Text)).evaluate()) {
              final r = t.getRect(find.byElementPredicate((x) => x == e));
              expect(outer.contains(r.topLeft) && r.right <= outer.right && r.bottom <= outer.bottom, isTrue,
                  reason: '$word x$text');
            }
          }
          expect(sheet.mounted, isTrue);
        }
      });
    }
  }

  testWidgets('the schedule sheet: a long date and time at 3.2x', (t) async {
    await pump(t, const Scaffold(body: ScheduleWorkoutSheet()), width: 360);
    await t.ensureVisible(find.byIcon(Icons.calendar_today).last);
    await t.pump();
    // A day of next month: "Sat, Jan 30", not "Today".
    await t.tap(find.byIcon(Icons.calendar_today).last);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Next month'));
    await t.pumpAndSettle();
    await t.tap(find.text('28').last);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.access_time).last);
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.keyboard_outlined));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, '12');
    await t.enterText(find.byType(TextFormField).last, '58');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.textContaining('12:58'), findsOneWidget);
    expect(find.text('Today'), findsNothing);
    for (final text in [1.3, 1.5, 2.0, 3.2]) {
      await pump(t, const Scaffold(body: ScheduleWorkoutSheet()), width: 360, text: text);
      expect(t.takeException(), isNull, reason: 'x$text');
      expect(find.textContaining('12:58'), findsOneWidget);
    }
  });
}
