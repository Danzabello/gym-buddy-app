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

/// The parts Home shares with Buddies that overflowed at large text.
/// That nothing changed at normal size is in home_unchanged_test.dart, and for
/// the buddy picker here.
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
  group('the buddy picker, 360 wide', () {
    const me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    final title = find.text('Choose Workout Buddy'), count = find.text('12 buddies');
    // Not the search field, which can scroll too.
    final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;

    Future<void> open(WidgetTester t, double text) async {
      FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
            'friendships' => [
                for (var i = 0; i < 12; i++) {'id': 'f$i', 'user_id': me, 'friend_id': 'u$i'},
              ],
            'user_profiles' => [
                for (var i = 0; i < 12; i++) {'id': 'u$i', 'display_name': 'Buddy $i', 'username': 'b$i'},
              ],
            _ => <Object>[],
          };
      await pump(t, const Scaffold(body: ScheduleWorkoutSheet()), width: 360, text: text);
      final buddy = find.text('12 buddies available');
      await t.ensureVisible(buddy);
      await t.pump();
      await t.tap(buddy);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    testWidgets('normal size: every part has its old place', (t) async {
      await open(t, 1);
      // Measured before the title could wrap (033c4b3). Left, top, width, height.
      String at(Finder f) {
        final r = t.getRect(f);
        return [r.left, r.top, r.width, r.height].map((v) => v.toStringAsFixed(1)).join(' ');
      }

      expect(at(title), '56.0 356.0 194.2 26.0');
      expect(at(count), '273.8 359.5 66.2 19.0');
      expect(at(find.byType(TextField)), '20.0 402.0 320.0 48.0');
      expect(at(find.text('Work out by yourself')), '78.0 500.0 113.8 17.0');
      expect(t.getRect(find.text('Buddy 0')).topLeft, const Offset(78, 552));
      // The title stays when the buddies scroll.
      await t.drag(find.text('Buddy 0'), const Offset(0, -200));
      await t.pumpAndSettle();
      expect(at(title), '56.0 356.0 194.2 26.0');
    });

    for (final text in [1.15, 3.2]) {
      testWidgets('text x$text: the title row fits, and the last buddy can be picked', (t) async {
        await open(t, text);
        for (final f in [title, count]) {
          final r = t.getRect(f);
          expect(r.left >= 56 && r.right <= 340, isTrue, reason: '$r');
        }
        expect(t.getRect(count).top, greaterThanOrEqualTo(t.getRect(title).bottom));

        final last = find.text('Buddy 11');
        await t.scrollUntilVisible(last, 150, scrollable: list);
        await t.pumpAndSettle();
        await t.tap(last);
        await t.pumpAndSettle();
        expect(title, findsNothing);
        expect(last, findsOneWidget); // on the sheet now
        expect(t.takeException(), isNull);
      });

      testWidgets('text x$text: a search that finds nobody says so', (t) async {
        await open(t, text);
        await t.scrollUntilVisible(find.byType(TextField), 100, scrollable: list);
        await t.enterText(find.byType(TextField), 'zzz');
        await t.pumpAndSettle();
        final none = find.text('No buddies found');
        // Below the title and the search at 3.2x; at 1.15x there is no list then.
        if (none.evaluate().isEmpty) await t.scrollUntilVisible(none, 100, scrollable: list);
        expect(none, findsOneWidget);
        expect(find.textContaining(RegExp(r'^Buddy \d')), findsNothing);
        expect(t.takeException(), isNull);
      });
    }
  });
}
