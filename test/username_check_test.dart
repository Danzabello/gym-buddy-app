import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/onboarding/onboarding_host.dart';
import 'package:gym_buddy_app/onboarding/onboarding_step_identity.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:http/http.dart' as http;

import 'support/fake_supabase_instance.dart';

/// Opens the identity step, types a username and waits for the answer.
Future<OnboardingHostState> _type(WidgetTester t, String username) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
    builder: (c, w) => MediaQuery(
      data: MediaQuery.of(c).copyWith(disableAnimations: true),
      child: w!,
    ),
    home: const OnboardingHost(),
  ));
  final host = t.state<OnboardingHostState>(find.byType(OnboardingHost));
  host.go(2);
  await _settle(t);
  final fields = find.descendant(
      of: find.byType(IdentityStep), matching: find.byType(TextField));
  await t.enterText(fields.at(0), 'Dan');
  await t.enterText(fields.at(1), '30');
  await t.enterText(fields.at(2), username);
  await _settle(t);
  return host;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _continue(WidgetTester t) async {
  final button = find.widgetWithText(ElevatedButton, 'Continue');
  await t.ensureVisible(button);
  await t.tap(button);
  await _settle(t);
}

void main() {
  setUpAll(() => FakeSupabaseInstance.init('me'));
  setUp(FakeSupabaseInstance.calls.clear);

  testWidgets('free: says Available, and Continue moves on', (t) async {
    FakeSupabaseInstance.reply = (_) => true;
    final host = await _type(t, 'New_name');
    expect(find.text('Available'), findsOneWidget);
    // One question to the server, and only through the function.
    expect(FakeSupabaseInstance.targets, ['is_username_available']);
    expect(jsonDecode(FakeSupabaseInstance.calls.single.body), {'p_username': 'New_name'});
    await _continue(t);
    expect(host.index, 3);
  });

  testWidgets('taken: says so, and Continue stays', (t) async {
    FakeSupabaseInstance.reply = (_) => false;
    final host = await _type(t, 'old_name');
    expect(find.text('Username already taken'), findsOneWidget);
    expect(find.text('Available'), findsNothing);
    await _continue(t);
    expect(host.index, 2);
  });

  for (final (what, reply) in [
    ('null, over the limit', null),
    ('an error', http.Response('{"message":"down"}', 400)),
  ]) {
    testWidgets('no answer ($what): never reads as free, and Continue stays', (t) async {
      FakeSupabaseInstance.reply = (_) => reply;
      final host = await _type(t, 'some_name');
      expect(find.text('Error checking username'), findsOneWidget);
      expect(find.text('Available'), findsNothing);
      expect(find.text('Username already taken'), findsNothing);
      await _continue(t);
      expect(host.index, 2);
    });
  }
}
