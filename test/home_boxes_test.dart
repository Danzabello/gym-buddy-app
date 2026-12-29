import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/data/coach_tips.dart';
import 'package:gym_buddy_app/home/coach_box.dart';
import 'package:gym_buddy_app/home/workout_box.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';

import 'support/roboto.dart';

const _name40 = 'Maximilian Bartholomew Featherstonehaugh';
final _now = DateTime(2026, 12, 29, 12);

Map<String, dynamic> _w(String status,
        {String owner = 'me', String? buddy, String? answer, String type = 'Upper Body', DateTime? at}) =>
    {
      'user_id': owner,
      'buddy_id': buddy,
      'buddy_status': answer,
      'status': status,
      'workout_type': type,
      'workout_time': '03:00:00', // the sender's own clock: never shown
      'planned_at': (at ?? DateTime(2026, 12, 29, 18)).toUtc().toIso8601String(),
      'creator': {'display_name': _name40},
    };

void main() {
  setUpAll(loadRoboto);

  group('what the workout box shows', () {
    final active = _w('in_progress');
    final invite = _w('scheduled', owner: 'sam', buddy: 'me', answer: 'pending');
    final planned = _w('scheduled');
    WorkoutBoxState state(List<Map<String, dynamic>> w) => todaysWorkoutBox(w, 'me').state;

    test('active, then invite, then planned, then nothing', () {
      expect(todaysWorkoutBox([planned, invite, active], 'me'),
          (state: WorkoutBoxState.active, workout: active));
      expect(todaysWorkoutBox([planned, invite], 'me'),
          (state: WorkoutBoxState.invite, workout: invite));
      expect(todaysWorkoutBox([planned], 'me'), (state: WorkoutBoxState.planned, workout: planned));
      expect(todaysWorkoutBox([], 'me'), (state: WorkoutBoxState.nothing, workout: null));
    });
    test('a workout I left is not active; one my buddy left is', () {
      expect(state([{...active, 'creator_cancelled': true}]), WorkoutBoxState.nothing);
      expect(state([{...active, 'buddy_cancelled': true}]), WorkoutBoxState.active);
    });
    test('an invite its sender cancelled is no invite', () {
      expect(state([{...invite, 'status': 'cancelled'}]), WorkoutBoxState.nothing);
    });
    test('my own invite, not answered yet, is planned', () {
      expect(state([_w('scheduled', buddy: 'sam', answer: 'pending')]), WorkoutBoxState.planned);
    });
  });

  Future<void> pump(WidgetTester t, Widget child,
      {double text = 1, bool reduce = false, Size size = const Size(376, 835)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 41);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text), disableAnimations: reduce),
        child: child!,
      ),
      home: Scaffold(body: Stack(children: [child])),
    ));
  }

  group('the workout box', () {
    late List<String> did;
    setUp(() => did = []);

    Future<void> show(WidgetTester t, List<Map<String, dynamic>> workouts,
        {double width = 156, double text = 1}) {
      final (:state, :workout) = todaysWorkoutBox(workouts, 'me');
      return pump(
        t,
        text: text,
        Positioned(
          left: 24,
          top: 300,
          width: width,
          child: WorkoutBox(
            state: state,
            workout: workout,
            loaded: true,
            now: _now,
            onContinue: () => did.add('continue'),
            onAnswer: ({required accept}) => did.add('accept $accept'),
            onView: () => did.add('view'),
            onPlan: () => did.add('plan'),
          ),
        ),
      );
    }

    for (final (name, row, small, label, action) in [
      ('active', _w('in_progress'), 'In progress', 'Upper Body workout, in progress. Continue', 'continue'),
      ('planned', _w('scheduled'), 'Today, 18:00', 'Planned workout: Upper Body. Today, 18:00. Open Schedule', 'view'),
      ('nothing', null, 'No invites today', 'No invites today. Plan workout', 'plan'),
    ]) {
      for (final width in [156.0, 148.0]) {
        testWidgets('$name, $width wide: 56 high, two whole lines, one action', (t) async {
          await show(t, [?row], width: width);
          expect(t.getSize(find.byType(WorkoutBox)), Size(width, 56));
          expect(find.text(small), findsOneWidget);
          for (final p in t.renderObjectList(find.descendant(
              of: find.byType(BoxText), matching: find.byType(RichText)))) {
            expect((p as dynamic).didExceedMaxLines, isFalse);
          }
          await t.tap(find.bySemanticsLabel(label));
          expect(did, [action]);
        });
      }
    }

    testWidgets("a buddy's plan in another timezone: my time, and my day", (t) async {
      await show(t, [_w('scheduled', at: DateTime(2026, 12, 30, 0, 30))]);
      expect(find.text('Tomorrow, 00:30'), findsOneWidget);
      expect(find.textContaining('03:00'), findsNothing);
    });

    for (final (width, text) in [(240.0, 1.0), (224.0, 1.0), (224.0, 1.15), (328.0, 2.0), (312.0, 2.0)]) {
      testWidgets('an invite from a name of 40 letters, $width wide, text x$text', (t) async {
        await show(t, [_w('scheduled', owner: 'sam', buddy: 'me', answer: 'pending')],
            width: width, text: text);
        expect(t.takeException(), isNull);
        final box = t.getRect(find.byType(WorkoutBox));
        if (text == 1) expect(box.height, 56);
        expect(find.bySemanticsLabel('$_name40 invites you. Upper Body, 18:00'), findsOneWidget);
        final no = t.getRect(find.bySemanticsLabel('Decline'));
        final yes = t.getRect(find.bySemanticsLabel('Accept'));
        expect((no.size, yes.size), (const Size(48, 48), const Size(48, 48)));
        expect(yes.right, lessThanOrEqualTo(box.right));
        expect(t.getRect(find.text(' invites you')).right, lessThanOrEqualTo(no.left));
        expect(t.getRect(find.text('Upper Body, 18:00')).right, lessThanOrEqualTo(no.left + .01));
        await t.tap(find.bySemanticsLabel('Decline'));
        await t.tap(find.bySemanticsLabel('Accept'));
        expect(did, ['accept false', 'accept true']);
      });
    }
  });

  group('Coach Max', () {
    final longest = coachTips.reduce(
        (a, b) => (a['tip'] as String).length >= (b['tip'] as String).length ? a : b);
    final bubble = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Tip from Coach Max');
    final box = find.byType(CoachBox);

    setUp(() => shownTab.value = null);
    tearDown(() => shownTab.value = null);

    Future<void> show(WidgetTester t,
        {Map<String, dynamic>? tip,
        double text = 1,
        bool reduce = false,
        Size size = const Size(376, 835),
        double top = 606}) =>
        pump(
          t,
          text: text,
          reduce: reduce,
          size: size,
          Positioned(
            left: 196,
            top: top,
            width: size.width - 220,
            child: CoachBox(tip: () => tip ?? longest),
          ),
        );
    // Never pumpAndSettle: he breathes for as long as he is on screen.
    Future<void> run(WidgetTester t, int ms) async {
      for (var i = 0; i < ms; i += 50) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    /// The last word's opacity.
    double lastWord(WidgetTester t, [Map<String, dynamic>? tip]) {
      final text = t.widget<Text>(find.byWidgetPredicate(
          (w) => w is Text && w.semanticsLabel == (tip ?? longest)['tip']));
      return ((text.textSpan! as TextSpan).children!.last as TextSpan).style!.color!.a;
    }

    Rect standing(WidgetTester t) => t.getRect(find.byType(AnimatedCoachMax).last);

    testWidgets('the bubble, the tail and he stand where the spec says', (t) async {
      await show(t);
      expect(t.getSize(box), const Size(156, 56));
      await t.tap(box);
      await run(t, 4000);
      expect(t.getRect(bubble), const Rect.fromLTWH(24, 406, 328, 144));
      expect(standing(t), const Rect.fromLTWH(16, 546, 136, 136));
      expect(
          t.getRect(find.byWidgetPredicate(
              (w) => w is CustomPaint && w.size == const Size(36, 24))),
          const Rect.fromLTWH(84, 549, 36, 24));
      expect(find.text('Coach Max · AI · ${longest['category']}'), findsOneWidget);
      expect(find.bySemanticsLabel(longest['tip'] as String), findsOneWidget);
      expect(lastWord(t), 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('the words come one by one; a tap jumps to the end, the next one closes', (t) async {
      await show(t);
      await t.tap(box);
      await run(t, 1200);
      expect(lastWord(t), 0);
      await t.tapAt(const Offset(200, 200));
      await t.pump();
      expect(lastWord(t), 1);
      expect(standing(t), const Rect.fromLTWH(16, 546, 136, 136));
      await run(t, 500);
      expect(bubble, findsOneWidget);
      await t.tapAt(const Offset(200, 200));
      await run(t, 500);
      expect(bubble, findsNothing);
      // His box is back, and works again.
      await t.tap(box);
      await run(t, 100);
      expect(bubble, findsOneWidget);
    });

    testWidgets('Close and Back close it, also while he talks', (t) async {
      await show(t);
      for (final close in <Future<void> Function()>[
        () => t.tap(find.bySemanticsLabel('Close')),
        () => t.binding.handlePopRoute(),
      ]) {
        await t.tap(box);
        await run(t, 1500);
        await close();
        await run(t, 500);
        expect(bubble, findsNothing);
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('it goes at once when another tab, page or sheet comes, or the phone turns', (t) async {
      await show(t);
      final home = t.element(box);
      for (final leave in <void Function()>[
        () => shownTab.value = AppTab.shop,
        () => showModalBottomSheet<void>(context: home, builder: (_) => const Text('a sheet')),
        () => t.view.physicalSize = const Size(835, 600),
      ]) {
        shownTab.value = AppTab.dashboard;
        await t.tap(box);
        await run(t, 1500);
        expect(bubble, findsOneWidget);
        leave();
        await run(t, 500);
        expect(bubble, findsNothing);
        expect(t.takeException(), isNull);
        if (find.text('a sheet').evaluate().isNotEmpty) {
          Navigator.of(home).pop();
          await run(t, 500);
        }
      }
    });

    testWidgets('reduced motion: everything there at once, and gone at once', (t) async {
      await show(t, reduce: true);
      await t.tap(box);
      await t.pump();
      await t.pump();
      expect(t.getRect(bubble), const Rect.fromLTWH(24, 406, 328, 144));
      expect(standing(t), const Rect.fromLTWH(16, 546, 136, 136));
      expect(lastWord(t), 1);
      expect(t.hasRunningAnimations, isFalse);
      await t.tapAt(const Offset(200, 200));
      await t.pump();
      await t.pump();
      expect(bubble, findsNothing);
    });

    testWidgets('every tip fits in 144 on my phone', (t) async {
      for (final tip in coachTips) {
        await show(t, tip: tip, reduce: true);
        await t.tap(box);
        await t.pump();
        await t.pump();
        expect(t.getSize(bubble).height, 144, reason: tip['tip'] as String);
        await t.tapAt(const Offset(200, 200));
        await t.pump();
        await t.pump();
      }
    });

    for (final (size, top) in const [
      (Size(376, 835), 606.0),
      (Size(360, 640), 420.0),
      (Size(360, 640), 60.0),
      (Size(360, 640), 600.0),
      (Size(835, 376), 200.0),
    ]) {
      for (final text in [1.0, 2.0]) {
        testWidgets('the longest tip on $size, his box at $top, text x$text', (t) async {
          await show(t, text: text, reduce: true, size: size, top: top);
          await t.tapAt(t.getTopLeft(box) + const Offset(30, 20));
          await t.pump();
          await t.pump();
          expect(t.takeException(), isNull);
          final r = t.getRect(bubble);
          expect(r.top, greaterThanOrEqualTo(49)); // clear of the status bar
          expect(r.height, greaterThanOrEqualTo(144));
          expect(standing(t).bottom, lessThanOrEqualTo(size.height + 4.01));
          // Whatever does not fit can be scrolled to.
          final tip = find.bySemanticsLabel(longest['tip'] as String);
          final scroll = t.state<ScrollableState>(
              find.descendant(of: bubble, matching: find.byType(Scrollable)));
          scroll.position.jumpTo(scroll.position.maxScrollExtent);
          await t.pump();
          expect(t.getRect(tip).bottom, lessThanOrEqualTo(r.bottom));
          if (size.height == 835) expect(scroll.position.maxScrollExtent, 0);
        });
      }
    }
  });
}
