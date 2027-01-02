import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/account_page.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/emerald_switch.dart';
import 'package:provider/provider.dart';

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

/// "Suggest me to others" on the Account page.
void main() {
  setUpAll(() async {
    await FakeSupabaseInstance.init('me');
    await loadRoboto();
  });

  var age = 30;
  bool? saved;
  DateTime joined = DateTime.now();
  Object? Function()? onSave;
  setUp(() {
    age = 30;
    saved = null;
    joined = DateTime.now().subtract(const Duration(days: 30));
    onSave = () => null;
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
          'get_my_profile' => {'age': age, 'created_at': joined.toUtc().toIso8601String(), 'suggest_me': saved},
          'user_profiles' when req.method == 'PATCH' => onSave!(),
          _ => {'username': 'sam_lifts'},
        };
  });

  Future<void> pump(WidgetTester t, {double text = 1, Size size = const Size(376, 835)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: const AccountPage(),
      ),
    ));
    await t.pumpAndSettle();
  }

  const title = 'Suggest me to others';
  bool on(WidgetTester t) => t.widget<EmeraldSwitch>(find.byType(EmeraldSwitch)).on;
  List<String> writes() => [for (final c in FakeSupabaseInstance.calls) if (c.method == 'PATCH') c.body];

  for (final (years, choice, want, who) in [
    (30, null, true, 'Adults'),
    (18, null, true, 'Adults'),
    (30, false, false, 'Adults'),
    (16, null, false, 'Under 18s'),
    (16, true, true, 'Under 18s'),
  ]) {
    testWidgets('age $years, saved $choice: ${want ? 'on' : 'off'}, for $who', (t) async {
      age = years;
      saved = choice;
      await pump(t);
      expect(find.text('$who with 2 or more buddies in common can see your username and avatar'), findsOneWidget);
      expect(on(t), want);
      // Between the username and Delete Account.
      final y = t.getCenter(find.text(title)).dy;
      expect(y, greaterThan(t.getCenter(find.text('Username')).dy));
      expect(y, lessThan(t.getCenter(find.text('Delete Account')).dy));
    });
  }

  testWidgets('an age that is not certain, or a failed read: no row, the rest is there', (t) async {
    age = 17;
    await pump(t);
    expect(find.text(title), findsNothing);
    expect(find.text('sam_lifts'), findsOneWidget);

    final base = FakeSupabaseInstance.reply;
    FakeSupabaseInstance.reply =
        (req) => req.url.pathSegments.last == 'get_my_profile' ? throw Exception('offline') : base(req);
    await t.pumpWidget(const SizedBox());
    await pump(t);
    await t.pump(const Duration(seconds: 20));
    expect(find.text(title), findsNothing);
    expect(find.text('Delete Account'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a tap saves the other choice, on my own row; a second tap waits for the first', (t) async {
    final held = Completer<Object?>();
    onSave = () => held.future;
    await pump(t);
    await t.tap(find.text(title));
    await t.pumpAndSettle();
    expect(on(t), false);
    await t.tap(find.text(title));
    await t.pumpAndSettle();
    expect(writes(), ['{"suggest_me":false}']);
    expect(FakeSupabaseInstance.calls.last.url.queryParameters['id'], 'eq.me');
    held.complete(null);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byType(EmeraldSwitch));
    await t.pumpAndSettle();
    expect((on(t), writes().last), (true, '{"suggest_me":true}'));
  });

  testWidgets('a save that failed: the switch goes back, and it says so', (t) async {
    onSave = () => throw Exception('offline');
    await pump(t);
    await t.tap(find.text(title));
    for (var i = 0; i < 20 && !on(t); i++) {
      await t.pump(const Duration(seconds: 1));
    }
    await t.pump(const Duration(milliseconds: 300));
    expect(on(t), true);
    expect(find.text("Couldn't save that. Check your internet and try again."), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
  });

  testWidgets('read out as one switch, with its state; the other rows are not switches', (t) async {
    final sem = t.ensureSemantics();
    await pump(t);
    expect(t.getSemantics(find.text(title)),
        isSemantics(hasToggledState: true, isToggled: true, hasTapAction: true));
    expect(t.getSemantics(find.text('Username')), isSemantics(hasToggledState: false));
    sem.dispose();
  });

  for (final text in const [2.0, 3.2]) {
    testWidgets('360 x 640, text x$text: nothing overflows', (t) async {
      await pump(t, text: text, size: const Size(360, 640));
      expect(t.takeException(), isNull);
    });
  }

  test('the age groups are the database\'s', () {
    final now = DateTime.utc(2027, 1, 2, 12);
    final fresh = DateTime.utc(2026, 12, 1);
    expect([for (final a in [16, 17, 18, 40]) suggestionGroup(a, fresh, now)], ['minor', null, 'adult', 'adult']);
    expect(suggestionGroup(16, DateTime.utc(2026, 1, 2, 12, 1), now), 'minor');
    expect(suggestionGroup(16, DateTime.utc(2026, 1, 2, 12), now), null); // a year on, may be 18
    expect(suggestionGroup(18, DateTime.utc(2020), now), 'adult');
  });
}
