import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/break_sheet.dart';
import 'package:gym_buddy_app/home/home_symbols.dart';
import 'package:gym_buddy_app/home/mountain_scene.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/home/week_calendar.dart';
import 'package:gym_buddy_app/home_screen.dart' show calendarMilestone;
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/utils/app_dates.dart';
import 'package:gym_buddy_app/widgets/workout_celebration.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'support/roboto.dart';

// The week of Monday 28 December 2026. "Today" is Saturday, 2 January.
final _saturday = DateTime(2027, 1, 2);
const _mon = '2026-12-28', _tue = '2026-12-29', _wed = '2026-12-30', _thu = '2026-12-31';
const _fri = '2027-01-01', _sat = '2027-01-02', _sun = '2027-01-03';

MyDays _days({
  Set<String> checkIns = const {},
  Set<String> breaks = const {},
  String? loadedOn = _sat,
  String? firstDay = '2026-01-01',
}) =>
    (checkIns: checkIns, breaks: breaks, loadedOn: loadedOn, firstDay: firstDay);

List<DayState> _week(DateTime today, MyDays days) => [
      for (final d in weekOf(today))
        dayState(localDateString(d), today: localDateString(today), days: days),
    ];

void main() {
  tzdata.initializeTimeZones();
  setUpAll(loadRoboto);

  test('the drawings: curves, and an arc that goes round the bottom', () {
    final arc = svgPath('M34.5 28A10.5 10.5 0 0 1 13.5 28Z').getBounds();
    expect(arc.top, closeTo(28, .01));
    expect(arc.bottom, closeTo(38.5, .01));
    final curve = svgPath('M24 9C30 17 34.5 21 34.5 28L24 28Z');
    expect(curve.contains(const Offset(30, 22)), isTrue);
    expect(curve.contains(const Offset(33, 12)), isFalse);
  });

  group('what a day is', () {
    test('every state in one week', () {
      expect(
          _week(_saturday,
              _days(firstDay: _tue, checkIns: {_wed}, breaks: {_thu})),
          [
            DayState.beforeJoined,
            DayState.forgotten, // the day I joined counts like any other
            DayState.checkedIn,
            DayState.onBreak,
            DayState.forgotten,
            DayState.today,
            DayState.toCome,
          ]);
    });
    test('checked in wins over a break, also today', () {
      final days = _days(checkIns: {_thu, _sat}, breaks: {_thu, _sat});
      expect(dayState(_thu, today: _sat, days: days), DayState.checkedIn);
      expect(dayState(_sat, today: _sat, days: days), DayState.checkedIn);
    });
    test('today on a break', () {
      expect(dayState(_sat, today: _sat, days: _days(breaks: {_sat})), DayState.onBreak);
    });
    test('joined today: nothing is forgotten', () {
      expect(_week(_saturday, _days(firstDay: _sat)), [
        for (var i = 0; i < 5; i++) DayState.beforeJoined,
        DayState.today,
        DayState.toCome,
      ]);
    });
    test('joined on Thursday: Monday to Wednesday are before that', () {
      expect(_week(_saturday, _days(firstDay: _thu, checkIns: {_thu})).take(5), [
        DayState.beforeJoined,
        DayState.beforeJoined,
        DayState.beforeJoined,
        DayState.checkedIn,
        DayState.forgotten,
      ]);
    });
    test('a check-in before the first day still shows', () {
      expect(dayState(_mon, today: _sat, days: _days(firstDay: _thu, checkIns: {_mon})),
          DayState.checkedIn);
    });
    test('a week that starts today: nothing before it, nothing forgotten', () {
      final monday = DateTime(2026, 12, 28);
      expect(_week(monday, _days(loadedOn: _mon)), [
        DayState.today,
        for (var i = 0; i < 6; i++) DayState.toCome,
      ]);
    });
    test('not loaded: dim, never forgotten; what is known still shows', () {
      final days = _days(loadedOn: null, checkIns: {_sat}, breaks: {_thu});
      expect(_week(_saturday, days), [
        DayState.notLoaded,
        DayState.notLoaded,
        DayState.notLoaded,
        DayState.onBreak,
        DayState.notLoaded,
        DayState.checkedIn,
        DayState.toCome,
      ]);
    });
    test('first day unknown: dim', () {
      expect(dayState(_mon, today: _sat, days: _days(firstDay: null)), DayState.notLoaded);
    });
    test('after midnight with yesterday\'s answers: yesterday is not known yet', () {
      final days = _days(loadedOn: _fri);
      expect(dayState(_thu, today: _sat, days: days), DayState.forgotten);
      expect(dayState(_fri, today: _sat, days: days), DayState.notLoaded);
    });
  });

  group('the first day', () {
    test('Sunday night in New York is Monday in UTC', () {
      const created = '2026-12-28T03:30:00Z';
      expect(firstDayOf(created, zone: tz.getLocation('America/New_York')), '2026-12-27');
      expect(firstDayOf(created, zone: tz.getLocation('Europe/Dublin')), _mon);
      expect(firstDayOf('2026-12-27T20:00:00Z', zone: tz.getLocation('Asia/Tokyo')), _mon);
    });
    test('on this phone without a zone', () {
      expect(firstDayOf('2026-12-28T03:30:00.123456Z'),
          localDateString(DateTime.utc(2026, 12, 28, 3, 30)));
    });
    test('unknown', () {
      expect(firstDayOf(null), isNull);
      expect(firstDayOf(''), isNull);
    });
  });

  test('a week in which the clocks change has seven days', () {
    // Dublin: 25 October 2026 and 28 March 2027 (both Sundays); New York: 8 March 2026.
    for (final today in [DateTime(2026, 10, 25), DateTime(2027, 3, 28), DateTime(2026, 3, 10)]) {
      final days = weekOf(today).map(localDateString).toSet();
      expect(days, hasLength(7));
      expect(weekOf(today).map((d) => d.weekday), [1, 2, 3, 4, 5, 6, 7]);
      expect(days, contains(localDateString(today)));
    }
  });

  test('breaks left: this week\'s breaks only, never below 0, unknown when not loaded', () {
    int? left(int? goal, Set<String> breaks, {String? loadedOn = _sat}) => breaksLeft(
        goal: goal, today: _saturday, days: _days(breaks: breaks, loadedOn: loadedOn));
    expect(left(2, {}), 2);
    expect(left(2, {_tue}), 1);
    expect(left(2, {_mon, _tue}), 0);
    expect(left(1, {_mon, _tue}), 0);
    expect(left(2, {'2026-12-27'}), 2, reason: 'last Sunday');
    expect(left(null, {}), isNull);
    expect(left(2, {}, loadedOn: null), isNull);
  });

  test('the milestone row', () {
    expect(calendarMilestone(0), (name: 'First Check-in', line: '1 day to go', progress: 0.0));
    expect(calendarMilestone(5), (name: 'On Fire', line: '2 days to go', progress: 0.5));
    expect(calendarMilestone(365),
        (name: 'Immortal', line: 'Every milestone reached', progress: 1.0));
    expect(calendarMilestone(null),
        (name: 'No streak yet', line: 'Your week still counts', progress: 0.0));
  });

  group('the card', () {
    var days = _days();
    var today = _saturday;
    var showBreaks = true;
    int? left = 2;
    var taps = 0;
    late StateSetter rebuild;
    final navigator = GlobalKey<NavigatorState>();

    setUp(() {
      days = _days();
      today = _saturday;
      showBreaks = true;
      left = 2;
      taps = 0;
    });

    Future<void> open(WidgetTester t,
        {Size size = const Size(376, 835), double text = 1, bool reduce = false, int streak = 1}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text), disableAnimations: reduce),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(builder: (_, set) {
              rebuild = set;
              return WeekCalendar(
                milestone: calendarMilestone(streak),
                today: today,
                days: days,
                showBreaks: showBreaks,
                breaksLeft: left,
                onBreaks: () => taps++,
              );
            }),
          ),
        ),
      ));
    }

    Finder symbol(HomeSymbol s) =>
        find.byWidgetPredicate((w) => w is HomeSymbolIcon && w.symbol == s && w.width != 22);
    double popScale(WidgetTester t, HomeSymbol s) => t
        .widget<ScaleTransition>(
            find.ancestor(of: symbol(s), matching: find.byType(ScaleTransition)).first)
        .scale
        .value;

    testWidgets('128 high on the phone and at 360, with the longest milestone', (t) async {
      for (final width in [376.0, 360.0]) {
        await open(t, size: Size(width, 835)); // Building Momentum
        expect(t.getSize(find.byType(WeekCalendar)), Size(width, WeekCalendar.height));
        showBreaks = false;
        rebuild(() {});
        await t.pump();
        expect(t.getSize(find.byType(WeekCalendar)).height, WeekCalendar.height,
            reason: 'nothing moves when the pill goes');
        showBreaks = true;
      }
    });

    testWidgets('the symbols and the words of each day', (t) async {
      final handle = t.ensureSemantics();
      days = _days(firstDay: _tue, checkIns: {_wed}, breaks: {_thu});
      await open(t);
      for (final label in [
        'Monday, before you joined',
        'Tuesday, forgotten',
        'Wednesday, checked in',
        'Thursday, break day',
        'Friday, forgotten',
        'Saturday, today, not checked in yet',
        'Sunday, coming up',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      expect(symbol(HomeSymbol.flame), findsOneWidget);
      expect(symbol(HomeSymbol.shield), findsOneWidget);
      expect(symbol(HomeSymbol.logs), findsNWidgets(2));
      expect(symbol(HomeSymbol.flameOutline), findsOneWidget);
      expect(symbol(HomeSymbol.flameFaint), findsOneWidget);
      expect(t.getSize(symbol(HomeSymbol.flame)), const Size(28, 36));
      expect(t.getSize(symbol(HomeSymbol.shield)), const Size(38, 38));
      final letters = {
        for (final x in t.widgetList<Text>(find.byType(Text))) x.data!: x.style!,
      };
      expect(letters['M']!.color, SceneColors.faintText);
      expect(letters['W']!.color, SceneColors.softText);
      expect(letters.values.where((s) => s.fontSize == 12 && s.color == SceneColors.cream && s.fontWeight == FontWeight.bold),
          isNotEmpty);
      handle.dispose();
    });

    testWidgets('not loaded reads as such', (t) async {
      final handle = t.ensureSemantics();
      days = _days(loadedOn: null);
      left = null;
      await open(t);
      expect(find.bySemanticsLabel('Friday, not loaded'), findsOneWidget);
      expect(symbol(HomeSymbol.logs), findsNothing);
      expect(find.text('Take a break'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the pill: its words, 48 to tap, and it opens at 0 too', (t) async {
      final handle = t.ensureSemantics();
      for (final (n, words) in [(2, '2 breaks left'), (1, '1 break left'), (0, '0 breaks left')]) {
        left = n;
        await open(t);
        expect(find.text(words), findsOneWidget);
        final box = find.bySemanticsLabel('$words. Take a break');
        expect(t.getSize(box).height, greaterThanOrEqualTo(48));
        taps = 0;
        await t.tapAt(t.getTopLeft(box) + const Offset(20, 2));
        expect(taps, 1);
      }
      handle.dispose();
    });

    testWidgets('a check-in pops in, only today and not on the first frame', (t) async {
      days = _days(checkIns: {_wed});
      await open(t);
      expect(popScale(t, HomeSymbol.flame), 1, reason: 'first frame');
      rebuild(() => days = _days(breaks: {_sat}));
      await t.pump();
      expect(popScale(t, HomeSymbol.shield), closeTo(.3, .01));
      expect(symbol(HomeSymbol.flameOutline), findsNothing);
      await t.pump(const Duration(milliseconds: 510));
      expect(popScale(t, HomeSymbol.shield), 1);
      // Another day arriving late does not pop.
      rebuild(() => days = _days(checkIns: {_wed}, breaks: {_sat}));
      await t.pump();
      expect(popScale(t, HomeSymbol.flame), 1);
    });

    testWidgets('while something covers Home, the pop waits', (t) async {
      await open(t);
      navigator.currentState!.push(DialogRoute<void>(
          context: navigator.currentContext!, builder: (_) => const Dialog(child: Text('card'))));
      await t.pumpAndSettle();
      rebuild(() => days = _days(checkIns: {_sat}));
      await t.pump();
      expect(symbol(HomeSymbol.flame), findsNothing);
      navigator.currentState!.pop();
      await t.pump();
      await t.pump();
      expect(symbol(HomeSymbol.flame), findsOneWidget);
      expect(popScale(t, HomeSymbol.flame), lessThan(1));
      await t.pumpAndSettle();
      expect(popScale(t, HomeSymbol.flame), 1);
    });

    testWidgets('behind the check-in celebration the pop waits until it has gone', (t) async {
      await open(t);
      final done = WorkoutCelebration.show(t.element(find.byType(WeekCalendar)), workoutType: 'Cardio');
      rebuild(() => days = _days(checkIns: {_sat}));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
        expect(symbol(HomeSymbol.flame), findsNothing);
      }
      WorkoutCelebration.hide();
      await done;
      await t.pump(const Duration(milliseconds: 390));
      expect(symbol(HomeSymbol.flame), findsNothing, reason: 'the card is still fading');
      await t.pump(const Duration(milliseconds: 20));
      await t.pump();
      expect(symbol(HomeSymbol.flame), findsOneWidget);
      expect(popScale(t, HomeSymbol.flame), lessThan(1));
      await t.pump(const Duration(seconds: 1));
      expect(popScale(t, HomeSymbol.flame), 1);
    });

    testWidgets('reduced motion: there at once', (t) async {
      await open(t, reduce: true);
      rebuild(() => days = _days(checkIns: {_sat}));
      await t.pump();
      expect(popScale(t, HomeSymbol.flame), 1);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('midnight: the week moves on without a pop', (t) async {
      days = _days(checkIns: {_sat});
      await open(t);
      rebuild(() => today = DateTime(2027, 1, 3));
      await t.pump();
      expect(popScale(t, HomeSymbol.flame), 1);
      expect(symbol(HomeSymbol.flameOutline), findsOneWidget);
      expect(dayState(_sun, today: _sun, days: days), DayState.today);
    });

    for (final width in [360.0, 376.0, 412.0]) {
      testWidgets('$width wide at double text: it grows, nothing is cut', (t) async {
        await open(t, size: Size(width, 835), text: 2);
        expect(t.takeException(), isNull);
        expect(t.getSize(find.byType(WeekCalendar)).height, greaterThan(WeekCalendar.height));
        for (final e in find.byType(Text).evaluate()) {
          final r = t.getRect(find.byWidget(e.widget));
          expect(r.left, greaterThanOrEqualTo(24));
          expect(r.right, lessThanOrEqualTo(width - 24));
        }
      });
    }

    testWidgets('text on the card can be read', (t) async {
      days = _days(firstDay: _thu);
      await open(t);
      for (final x in t.widgetList<Text>(find.byType(Text))) {
        expect(AppColors.contrastRatio(x.style!.color!, SceneColors.glass), greaterThan(4.5),
            reason: x.data);
      }
    });
  });

  group('the break sheet', () {
    late Future<bool> answer;

    Future<void> open(WidgetTester t, {required int left, Size size = const Size(376, 835), double text = 1, bool reduce = false}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text), disableAnimations: reduce),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => answer = showBreakSheet(context, left: left),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pump();
      if (reduce) return;
      await t.pumpAndSettle();
    }

    testWidgets('the words, and yes', (t) async {
      await open(t, left: 2);
      expect(find.text('Take a break day?'), findsOneWidget);
      expect(find.text('2 left until next week'), findsOneWidget);
      expect(
          find.text('Taking a break counts as your workout for today without breaking your streak. '
              'Feel like training later? Just check in and you get the break day back.'),
          findsOneWidget);
      expect(t.getSize(find.byType(FilledButton)).height, 56);
      expect(t.getSize(find.byType(TextButton).last).height, greaterThanOrEqualTo(48));
      await t.tap(find.text('Yes, take a break'));
      await t.pumpAndSettle();
      expect(await answer, isTrue);
    });

    testWidgets('Cancel, and a tap outside, are no', (t) async {
      await open(t, left: 1);
      expect(find.text('1 left until next week'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await answer, isFalse);
      await open(t, left: 1);
      await t.tapAt(const Offset(180, 40));
      await t.pumpAndSettle();
      expect(await answer, isFalse);
    });

    testWidgets('with 0 left it explains, and yes does nothing', (t) async {
      await open(t, left: 0);
      expect(find.text('0 left until next week'), findsOneWidget);
      expect(find.text('You\'ve used all your break days this week. Check back Monday!'),
          findsOneWidget);
      await t.tap(find.text('Yes, take a break'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.byType(BreakSheet), findsOneWidget);
    });

    testWidgets('reduced motion: there at once', (t) async {
      await open(t, left: 2, reduce: true);
      expect(t.getRect(find.byType(BreakSheet)).bottom, 835);
    });

    for (final size in const [Size(360, 640), Size(835, 376)]) {
      testWidgets('double text on $size: it scrolls, nothing overflows', (t) async {
        await open(t, left: 2, size: size, text: 2);
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.text('Cancel'));
        await t.pumpAndSettle();
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(await answer, isFalse);
      });
    }
  });
}
