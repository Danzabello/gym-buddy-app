import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/coin_service.dart';

import 'support/fake_supabase.dart';

const _me = '11111111-1111-4111-8111-111111111111';

void main() {
  group('CoinService.equipItem', () {
    test('sends one equip_shop_item call and no table write', () async {
      final server = FakeSupabase()..reply = (_) => true;
      final ok = await CoinService(client: server.client).equipItem(itemId: 'ring-1');

      expect(ok, isTrue);
      expect(server.calls, hasLength(1));
      expect(server.calls.single.method, 'POST');
      expect(server.target(0), 'equip_shop_item');
      expect(server.body(0), {'p_shop_item_id': 'ring-1'});
    });

    test('an item the server refuses is reported as not equipped', () async {
      final server = FakeSupabase()..reply = (_) => false;
      expect(await CoinService(client: server.client).equipItem(itemId: 'x'), isFalse);
      expect(server.calls, hasLength(1));
    });

    test('a server error or a dropped connection is false, not thrown', () async {
      final refused = FakeSupabase()
        ..status = 403
        ..reply = (_) => {'message': 'permission denied', 'code': '42501'};
      expect(await CoinService(client: refused.client).equipItem(itemId: 'x'), isFalse);

      final offline = FakeSupabase()..down = true;
      expect(await CoinService(client: offline.client).equipItem(itemId: 'x'), isFalse);
    });
  });

  group('CoinService.getBalanceOrNull', () {
    test('a real balance of 0 is 0, not null', () async {
      final server = FakeSupabase()..reply = (_) => {'coin_balance': 0};
      await server.signIn(_me);
      expect(await CoinService(client: server.client).getBalanceOrNull(), 0);
    });

    test('a failed read is null, while getBalance keeps answering 0', () async {
      final server = FakeSupabase()..status = 400;
      await server.signIn(_me);
      final svc = CoinService(client: server.client);
      expect(await svc.getBalanceOrNull(), isNull);
      expect(await svc.getBalance(), 0);
    });

    test('nobody signed in is null', () async {
      final server = FakeSupabase();
      expect(await CoinService(client: server.client).getBalanceOrNull(), isNull);
      expect(server.calls, isEmpty);
    });
  });

  group('CoinService.previewCheckinCoins', () {
    const full = {
      'total': 15,
      'base': 10,
      'coop': 5,
      'milestone': 0,
      'invite_bonus': 0,
      'capped': false,
      'reason': 'ok',
    };

    test(
      'a valid answer parses, from one preview_checkin_coins call with no arguments',
      () async {
        final server = FakeSupabase()..reply = (_) => full;
        await server.signIn(_me);
        final p = await CoinService(
          client: server.client,
        ).previewCheckinCoins();
        expect(p!.total, 15);
        expect(p.base, 10);
        expect(p.coop, 5);
        expect(p.reason, CoinPreviewReason.ok);
        expect(p.capped, isFalse);
        expect(server.calls, hasLength(1));
        expect(server.target(0), 'preview_checkin_coins');
        expect(server.body(0), anyOf(isNull, isEmpty));
      },
    );

    test('every reason the server can send maps', () {
      for (final e in {
        'already_checked_in': CoinPreviewReason.alreadyCheckedIn,
        'daily_limit': CoinPreviewReason.dailyLimit,
        'day_not_closed': CoinPreviewReason.dayNotClosed,
        'no_teams': CoinPreviewReason.noTeams,
        'not_eligible': CoinPreviewReason.notEligible,
      }.entries) {
        expect(
          CoinPreview.fromJson({'total': 0, 'reason': e.key})!.reason,
          e.value,
        );
      }
    });

    test('null, junk and half answers are unknown, never 0', () {
      for (final bad in <Object?>[
        null,
        [],
        'x',
        {'total': 5},
        {'reason': 'ok'},
        {'total': -1, 'reason': 'ok'},
        {'total': '5', 'reason': 'ok'},
        {'total': 5, 'reason': 'maybe'},
        {'total': 5, 'reason': 'ok', 'coop': -5},
        {'total': 5, 'reason': 'ok', 'base': 2.5},
      ]) {
        expect(CoinPreview.fromJson(bad), isNull, reason: '$bad');
      }
    });

    test(
      'a server error, a dropped connection or a timeout is unknown',
      () async {
        final refused = FakeSupabase()
          ..status = 404
          ..reply = (_) => {
            'message': 'function not found',
            'code': 'PGRST202',
          };
        expect(
          await CoinService(client: refused.client).previewCheckinCoins(),
          isNull,
        );

        final offline = FakeSupabase()..down = true;
        expect(
          await CoinService(client: offline.client).previewCheckinCoins(),
          isNull,
        );

        final slow = FakeSupabase()
          ..delay = const Duration(milliseconds: 300)
          ..reply = (_) => full;
        expect(
          await CoinService(
            client: slow.client,
          ).previewCheckinCoins(timeout: const Duration(milliseconds: 20)),
          isNull,
        );
      },
    );
  });
}
