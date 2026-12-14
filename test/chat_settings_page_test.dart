import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/chat_settings_page.dart';
import 'package:gym_buddy_app/services/chat_service.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';

import 'support/fake_supabase_instance.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-0001-4aaa-8aaa-aaaaaaaaaaaa';
const _alex = 'bbbbbbbb-0002-4aaa-8aaa-aaaaaaaaaaaa';
const _rex = 'bbbbbbbb-0003-4aaa-8aaa-aaaaaaaaaaaa'; // blocked, with a mute left over

/// Rows the fake server holds; the RPCs change them like the real ones.
late Map<String, String?> _mutes;
late Set<String> _blocks;
late Set<String> _down; // tables and RPCs that fail
String _samName = 'Sam';

Object? _server(dynamic req) {
  final name = req.url.pathSegments.last as String;
  if (_down.contains(name)) throw const SocketException('down');
  final body = req.body as String;
  switch (name) {
    case 'chat_mutes':
      return [
        for (final e in _mutes.entries) {'buddy_id': e.key, 'muted_until': e.value},
      ];
    case 'chat_blocks':
      return [
        for (final b in _blocks) {'blocked_id': b},
      ];
    case 'friendships':
      return [
        {'id': 'f1', 'user_id': _me, 'friend_id': _sam, 'status': 'accepted'},
        {'id': 'f2', 'user_id': _alex, 'friend_id': _me, 'status': 'accepted'},
      ];
    case 'user_profiles':
      final ids = req.url.queryParameters['id'] as String;
      return [
        for (final (id, n) in [(_sam, _samName), (_alex, 'Alex'), (_rex, 'Rex')])
          if (ids.contains(id)) {'id': id, 'display_name': n, 'avatar_id': null},
      ];
    case 'clear_chat_mute':
      _mutes.removeWhere((id, _) => body.contains(id));
      return null;
    case 'unblock_user':
      final had = _blocks.any(body.contains);
      _blocks.removeWhere(body.contains);
      return had;
  }
  return [];
}

Future<void> _pump(WidgetTester t, {double scale = 1, Future<bool> Function()? openPolicy}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: ChatSettingsPage(openPolicy: openPolicy ?? () async => true),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => FakeSupabaseInstance.init(_me));
  setUp(() {
    _mutes = {};
    _blocks = {};
    _down = {};
    _samName = 'Sam';
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = _server;
    ChatService.session = null;
  });

  String inHours(double h) => DateTime.now().toUtc().add(Duration(minutes: (h * 60).round())).toIso8601String();

  testWidgets('muted and blocked rows; a left-over mute of a non-buddy and an old mute are not listed', (t) async {
    _mutes = {_sam: inHours(4.5), _alex: null, _rex: null};
    _blocks = {_rex};
    await _pump(t);
    expect(find.text('Profile · Settings'), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
    expect(
      find.text(
        "Only your buddies can message you. Messages disappear 24 h after they're sent. "
        "Your buddy sees when you've read their message.",
      ),
      findsOneWidget,
    );
    expect(find.text('MUTED'), findsOneWidget);
    expect(find.text('Muted for 5 more hours'), findsOneWidget);
    expect(find.text('Muted until you turn it back on'), findsOneWidget);
    expect(find.text('Unmute'), findsNWidgets(2));
    expect(find.text('BLOCKED'), findsOneWidget);
    expect(find.text('Rex'), findsOneWidget, reason: 'under BLOCKED only');
    expect(find.text("Unblocking won't restore the buddy or streak"), findsOneWidget);
    expect(find.text('Nothing muted or blocked.'), findsNothing);
    for (final b in find.byType(OutlinedButton).evaluate()) {
      expect(b.size!.height, greaterThanOrEqualTo(44));
    }
  });

  testWidgets('an ended mute is not listed; both empty shows one line and no empty section', (t) async {
    _mutes = {_sam: inHours(-1)};
    await _pump(t);
    expect(find.text('Nothing muted or blocked.'), findsOneWidget);
    expect(find.text('MUTED'), findsNothing);
    expect(find.text('BLOCKED'), findsNothing);
    expect(find.text('COMING LATER'), findsOneWidget);
  });

  testWidgets('Unmute and Unblock act at once and refresh; a section hides once empty', (t) async {
    _mutes = {_sam: null};
    _blocks = {_rex};
    await _pump(t);
    await _tap(t, 'Unmute');
    expect(FakeSupabaseInstance.targets, contains('clear_chat_mute'));
    expect(find.text('MUTED'), findsNothing);
    expect(find.text('BLOCKED'), findsOneWidget);
    final reads = FakeSupabaseInstance.targets.where((x) => x == 'chat_blocks').length;
    await _tap(t, 'Unblock');
    expect(FakeSupabaseInstance.targets.where((x) => x == 'chat_blocks').length, reads + 1, reason: 'reloaded');
    expect(find.text('Nothing muted or blocked.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('"nothing to remove" is a quiet success', (t) async {
    _blocks = {_rex};
    await _pump(t);
    _blocks = {}; // unblocked on another phone: unblock_user now answers false
    await _tap(t, 'Unblock');
    expect(find.text('Rex'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('failures keep the row and say so plainly', (t) async {
    _mutes = {_sam: null};
    _blocks = {_rex};
    await _pump(t);
    _down = {'clear_chat_mute', 'unblock_user', 'chat_mutes'};
    await _tap(t, 'Unmute');
    await t.pump(const Duration(seconds: 3)); // the reload is still retrying
    await t.pump();
    expect(find.text("Couldn't unmute Sam. Please try again."), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    ScaffoldMessenger.of(t.element(find.byType(ListView))).clearSnackBars();
    await t.pumpAndSettle();
    await _tap(t, 'Unblock');
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.text("Couldn't unblock Rex. Please try again."), findsOneWidget);
    expect(t.widget<OutlinedButton>(find.byType(OutlinedButton).last).enabled, isTrue, reason: 'it can be tried again');
    await t.pump(const Duration(seconds: 20)); // let the retries end
  });

  testWidgets('a failed first load: one sentence and Try again', (t) async {
    _mutes = {_sam: null};
    _down = {'chat_blocks'};
    await _pump(t);
    expect(find.text("Couldn't load your chat settings."), findsOneWidget);
    expect(find.text('Nothing muted or blocked.'), findsNothing);
    _down = {};
    await _tap(t, 'Try again');
    expect(find.text('Sam'), findsOneWidget);
  });

  testWidgets('read receipts: on, disabled, and spoken as not available', (t) async {
    final sem = t.ensureSemantics();
    await _pump(t);
    final s = t.widget<Switch>(find.byType(Switch));
    expect((s.value, s.onChanged), (true, null));
    expect(find.text("Turn off and you won't see theirs either"), findsOneWidget);
    final node = t.getSemantics(find.bySemanticsLabel('Read receipts, coming later, not available'));
    expect(node, isSemantics(hasEnabledState: true, isEnabled: false, hasTapAction: false));
    sem.dispose();
  });

  testWidgets('the privacy link opens the policy; a failure says so', (t) async {
    var opened = 0;
    await _pump(t, openPolicy: () async => ++opened == 1);
    await _tap(t, 'How chat data is handled (Privacy policy)');
    expect(opened, 1);
    expect(find.byType(SnackBar), findsNothing);
    await _tap(t, 'How chat data is handled (Privacy policy)');
    expect(find.text("Couldn't open the privacy policy."), findsOneWidget);
  });

  testWidgets('spoken labels name the person on each button', (t) async {
    final sem = t.ensureSemantics();
    _mutes = {_sam: null};
    _blocks = {_rex};
    await _pump(t);
    expect(find.bySemanticsLabel('Unmute Sam'), findsOneWidget);
    expect(find.bySemanticsLabel('Unblock Rex'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^(S\n)?Sam\nMuted until you turn it back on$')), findsOneWidget);
    sem.dispose();
  });

  for (final scale in [2.0, 3.0]) {
    testWidgets('text at ${scale}x: nothing overflows, a long name is cut', (t) async {
      _samName = 'Bartholomew Montgomery-Fitzgerald the Third';
      _mutes = {_sam: null};
      _blocks = {_rex};
      await _pump(t, scale: scale);
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text(_samName), 100, scrollable: list);
      final name = t.widget<Text>(find.text(_samName));
      expect((name.maxLines, name.overflow), (1, TextOverflow.ellipsis));
      await t.scrollUntilVisible(find.textContaining('How chat data'), 100, scrollable: list);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('nothing orange on the page', (t) async {
    _mutes = {_sam: null};
    _blocks = {_rex};
    await _pump(t);
    final c = AppColors.fromAccent(AccentPalette.emeraldInk);
    final colors = <Color?>[
      for (final w in t.widgetList<Text>(find.byType(Text))) w.style?.color,
      for (final w in t.widgetList<Material>(find.byType(Material))) w.color,
      for (final w in t.widgetList<Container>(find.byType(Container)))
        if (w.decoration case BoxDecoration(:final color)) color,
      for (final w in t.widgetList<OutlinedButton>(find.byType(OutlinedButton))) w.style!.foregroundColor!.resolve({}),
      for (final w in t.widgetList<TextButton>(find.byType(TextButton))) w.style!.foregroundColor!.resolve({}),
    ];
    expect(colors.where({c.streakOrange, c.actionDeep}.contains), isEmpty);
  });
}
