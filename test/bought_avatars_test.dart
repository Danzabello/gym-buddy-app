import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/data/avatar_catalog.dart';
import 'package:gym_buddy_app/pages/wardrobe/bought_avatars.dart';
import 'package:gym_buddy_app/pages/wardrobe/wardrobe_selection_state.dart';
import 'package:gym_buddy_app/services/coin_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatar_picker_screen.dart';
import 'package:gym_buddy_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';

import 'support/fake_supabase.dart';
import 'support/fake_supabase_instance.dart';
import 'support/shop_items.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _bought = {
  'alien': '👽',
  'ninja': '🥷',
  'phoenix': '🦅',
  'unicorn': '🦄',
  'dragon': '🐉',
};

void main() {
  setUpAll(() => FakeSupabaseInstance.init(_me));

  Widget app(Widget child) => ChangeNotifierProvider(
        create: (_) => AccentThemeProvider(),
        child: MaterialApp(
          theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
          home: Scaffold(body: child),
        ),
      );

  WardrobeSelectionState selection() => WardrobeSelectionState.fromParts((
        profile: (avatarId: 'bear', border: AvatarBorderStyle.simple),
        ringItems: const [],
        unlocks: const [],
        level: 50,
      ), editable: true);

  group('"Put it on" saves the app\'s id, and that id draws the avatar', () {
    for (final MapEntry(key: id, value: emoji) in _bought.entries) {
      testWidgets(id, (t) async {
        final server = FakeSupabase()..reply = (_) => true;
        final item = shopCatalogue(owned: {id}).firstWhere((i) => i.id == id);
        expect(item.assetId, 'avatar_$id', reason: 'the database id has the prefix');

        final ok = await t.runAsync(() async {
          await server.signIn(_me);
          return CoinService(client: server.client).wearItem(item);
        });
        expect(ok, isTrue);
        expect(server.target(0), 'equip_shop_item');
        expect(server.target(1), 'user_profiles');
        expect(server.calls[1].method, 'PATCH');
        expect(server.query(1)['id'], 'eq.$_me');
        final saved = server.body(1)['avatar_id'] as String;
        expect(saved, id);

        await t.pumpWidget(app(UserAvatar(avatarId: saved)));
        expect(find.text(emoji), findsOneWidget);
        expect(find.text('🦁'), findsNothing);
        expect(avatarCatalogById(saved).name, item.name);
      });
    }
  });

  test('an avatar the server refuses is never written to the profile', () async {
    final server = FakeSupabase()..reply = (_) => false;
    await server.signIn(_me);
    final item = shopCatalogue().firstWhere((i) => i.id == 'alien');
    expect(await CoinService(client: server.client).wearItem(item), isFalse);
    expect(server.calls, hasLength(1));
  });

  test('a ring only goes through equip_shop_item', () async {
    final server = FakeSupabase()..reply = (_) => true;
    await server.signIn(_me);
    final item = shopCatalogue().firstWhere((i) => i.id == 'mint');
    expect(await CoinService(client: server.client).wearItem(item), isTrue);
    expect(server.calls, hasLength(1));
  });

  testWidgets('the wardrobe lists only the bought ones, and they can be worn', (t) async {
    final state = selection();
    await t.pumpWidget(app(ChangeNotifierProvider.value(
      value: state,
      child: BoughtAvatars(load: () async => shopCatalogue(owned: {'ninja', 'dragon', 'shark'})),
    )));
    await t.pump();
    expect(find.text('Ninja'), findsOneWidget);
    expect(find.text('Dragon'), findsOneWidget);
    expect(find.text('Shark'), findsNothing, reason: 'the tree shows it');
    for (final name in ['Alien', 'Phoenix', 'Unicorn']) {
      expect(find.text(name), findsNothing);
    }
    await t.tap(find.text('Ninja'));
    expect(state.avatarId, 'ninja');
    state.dispose();
  });

  testWidgets('with none bought, at any level, the wardrobe shows nothing', (t) async {
    await t.pumpWidget(app(ChangeNotifierProvider(
      create: (_) => selection(),
      child: BoughtAvatars(load: () async => shopCatalogue()),
    )));
    await t.pump();
    expect(find.byType(UserAvatar), findsNothing);
    expect(find.text('Bought'), findsNothing);
  });

  testWidgets('the avatar picker never offers them, locked or unlocked', (t) async {
    t.view.physicalSize = const Size(400, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // Even a stray unlock row for each must not bring one up.
    FakeSupabaseInstance.reply = (_) => [
          for (final id in _bought.keys) {'shop_item_id': id, 'unlock_reason': 'level_3'},
        ];
    await t.pumpWidget(app(AvatarPickerScreen(onComplete: () {})));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Gorilla'), findsOneWidget, reason: 'the earnable grid is on screen');
    for (final id in _bought.keys) {
      expect(find.text(avatarCatalogById(id).name), findsNothing);
      if (id != 'phoenix') expect(find.text(_bought[id]!), findsNothing); // Eagle's emoji too
    }
    await t.pumpWidget(const SizedBox());
  });

  test('none of them is a starter', () {
    for (final id in _bought.keys) {
      expect(avatarCatalogById(id).isStarter, isFalse);
    }
    expect([for (final a in avatarCatalog) if (a.isStarter) a.id], ['lion', 'wolf', 'bear']);
  });
}
