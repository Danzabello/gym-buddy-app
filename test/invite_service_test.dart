import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/invite_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<String?> _pending() => InviteService().pendingInviteCode();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('parseInviteReferrer', () {
    test('takes the exact form the invite page sends', () {
      expect(parseInviteReferrer('invite_code=3F9A21BC'), '3F9A21BC');
    });

    test('upper-cases a lower-case code', () {
      expect(parseInviteReferrer('invite_code=3f9a21bc'), '3F9A21BC');
    });

    test('ignores extra parameters', () {
      expect(parseInviteReferrer('invite_code=3F9A21BC&utm_source=x'), isNull);
      expect(parseInviteReferrer('utm_source=x&invite_code=3F9A21BC'), isNull);
    });

    test('ignores the wrong length', () {
      expect(parseInviteReferrer('invite_code=3F9A21B'), isNull);
      expect(parseInviteReferrer('invite_code=3F9A21BCD'), isNull);
      expect(parseInviteReferrer('invite_code='), isNull);
    });

    test('ignores junk', () {
      expect(parseInviteReferrer(null), isNull);
      expect(parseInviteReferrer(''), isNull);
      expect(parseInviteReferrer('utm_source=google-play&utm_medium=organic'), isNull);
      expect(parseInviteReferrer('invite_code=3F9A-1BC'), isNull);
      expect(parseInviteReferrer('invite_code=3F9A21B%'), isNull);
      expect(parseInviteReferrer(' invite_code=3F9A21BC'), isNull);
      expect(parseInviteReferrer('INVITE_CODE=3F9A21BC'), isNull);
    });
  });

  test('normalizeInviteCode', () {
    expect(normalizeInviteCode(' 3f9a21bc '), '3F9A21BC');
    expect(normalizeInviteCode('3F9A'), isNull);
    expect(normalizeInviteCode('3F9A21B!'), isNull);
  });

  group('inviteAnswerFrom', () {
    Map<String, dynamic> who(String state) =>
        {'inviter_id': 'u1', 'name': ' Sam ', 'avatar_id': 'bear', 'avatar_border': null, 'state': state};

    test('maps each server state and keeps the inviter', () {
      expect(inviteAnswerFrom(who('invite')).state, InviteSheetState.invite);
      expect(inviteAnswerFrom(who('done')).state, InviteSheetState.done);
      expect(inviteAnswerFrom(who('already_buddies')).state, InviteSheetState.alreadyBuddies);
      final a = inviteAnswerFrom(who('done'));
      expect((a.inviterId, a.name, a.avatarId), ('u1', 'Sam', 'bear'));
    });

    test('null is a dead link, with no name', () {
      final a = inviteAnswerFrom(null);
      expect(a.state, InviteSheetState.linkDead);
      expect(a.name, isNull);
    });

    test('an answer it does not know is try again', () {
      expect(inviteAnswerFrom(who('later')).state, InviteSheetState.couldNotAdd);
      expect(inviteAnswerFrom('u1').state, InviteSheetState.couldNotAdd);
    });
  });

  test('preview and join call one RPC each, and any error is couldNotAdd', () async {
    final calls = <String>[];
    Future<Object?> ok(String fn, Map<String, dynamic> p) async {
      calls.add('$fn ${p['p_code']}');
      return {'inviter_id': 'u1', 'name': 'Sam', 'state': fn == 'join_buddy_invite' ? 'done' : 'invite'};
    }
    expect((await InviteService().previewInvite('3F9A21BC', rpc: ok)).state, InviteSheetState.invite);
    expect((await InviteService().joinInvite('3F9A21BC', rpc: ok)).state, InviteSheetState.done);
    expect(calls, ['preview_buddy_invite 3F9A21BC', 'join_buddy_invite 3F9A21BC']);
    for (final err in <Object>[
      const SocketException('down'),
      const PostgrestException(message: 'too_many_attempts', code: 'P0001'),
    ]) {
      Future<Object?> fail(String fn, Map<String, dynamic> p) async => throw err;
      expect((await InviteService().previewInvite('3F9A21BC', rpc: fail)).state, InviteSheetState.couldNotAdd);
      expect((await InviteService().joinInvite('3F9A21BC', rpc: fail)).state, InviteSheetState.couldNotAdd);
    }
  });

  test('redeem says malformed before calling the server', () async {
    // No Supabase client exists in this test, so any RPC would throw.
    final r = await InviteService().redeem('3F9A');
    expect(r.status, InviteRedeemStatus.malformed);
  });

  group('redeem', redeemTests);

  group('pending code lifecycle', () {
    test('the referrer is stored once', () async {
      var reads = 0;
      Future<String?> read() async {
        reads++;
        return 'invite_code=3F9A21BC';
      }
      await InviteService().readInstallReferrerOnce(read);
      expect(await _pending(), '3F9A21BC');
      await InviteService().clearPendingInviteCode();
      await InviteService().readInstallReferrerOnce(read);
      expect(reads, 1);
      expect(await _pending(), isNull);
    });

    test('a failed referrer read still counts as done', () async {
      var reads = 0;
      Future<String?> read() async {
        reads++;
        throw Exception('no Play');
      }
      await InviteService().readInstallReferrerOnce(read);
      await InviteService().readInstallReferrerOnce(read);
      expect(reads, 1);
      expect(await _pending(), isNull);
    });

    test('the referrer does not overwrite a code a link stored', () async {
      await InviteService().storePendingInviteCode('AAAA1111');
      await InviteService()
          .readInstallReferrerOnce(() async => 'invite_code=BBBB2222');
      expect(await _pending(), 'AAAA1111');
    });

    test('a link stores only a valid code', () async {
      await InviteService.storeCodeFromLink(
          Uri.parse('https://x.supabase.co/functions/v1/invite-redirect?code=3f9a21bc'));
      expect(await _pending(), '3F9A21BC');
      await InviteService.storeCodeFromLink(
          Uri.parse('https://x.supabase.co/functions/v1/invite-redirect?code=<script>'));
      expect(await _pending(), '3F9A21BC');
    });

    test('is cleared on sign-out', () async {
      await InviteService().storePendingInviteCode('3F9A21BC');
      await InviteService.onAuthEvent(AuthChangeEvent.tokenRefreshed);
      expect(await _pending(), '3F9A21BC');
      await InviteService.onAuthEvent(AuthChangeEvent.signedOut);
      expect(await _pending(), isNull);
    });

    test('is cleared on close only if it is still the same code', () async {
      await InviteService().storePendingInviteCode('AAAA1111');
      await InviteService().clearPendingCodeIf('BBBB2222');
      expect(await _pending(), 'AAAA1111');
      await InviteService().clearPendingCodeIf('AAAA1111');
      expect(await _pending(), isNull);
    });

    test('a stored link or referrer code tells Home', () async {
      final before = InviteService.linkArrived.value;
      await InviteService.storeCodeFromLink(
          Uri.parse('https://x.supabase.co/functions/v1/invite-redirect?code=<script>'));
      expect(InviteService.linkArrived.value, before);
      await InviteService.storeCodeFromLink(
          Uri.parse('https://x.supabase.co/functions/v1/invite-redirect?code=3f9a21bc'));
      expect(InviteService.linkArrived.value, before + 1);
      await InviteService().clearPendingInviteCode();
      await InviteService().readInstallReferrerOnce(() async => 'invite_code=BBBB2222');
      expect(InviteService.linkArrived.value, before + 2);
    });
  });
}

/// join_buddy_invite answers [join].
class _Server {
  final Object? Function() join;
  final calls = <String>[];
  _Server(this.join);

  Future<Object?> rpc(String fn, Map<String, dynamic> params) async {
    calls.add(fn);
    return join();
  }

  Future<InviteRedeemResult> redeem(String code) => InviteService().redeem(code, rpc: rpc);
}

Map<String, dynamic> _answer(String state) => {'inviter_id': 'inviter-1', 'name': 'Sam', 'state': state};

void redeemTests() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('done and already buddies are paired in one call and clear the waiting code', () async {
    for (final state in ['done', 'already_buddies']) {
      await InviteService().storePendingInviteCode('3F9A21BC');
      final s = _Server(() => _answer(state));
      final r = await s.redeem('3F9A21BC');
      expect((r.status, r.inviterId), (InviteRedeemStatus.paired, 'inviter-1'));
      expect(s.calls, ['join_buddy_invite']);
      expect(await _pending(), isNull);
    }
  });

  test('an invalid waiting code is dropped', () async {
    await InviteService().storePendingInviteCode('3F9A21BC');
    final s = _Server(() => null);
    expect((await s.redeem('3F9A21BC')).status, InviteRedeemStatus.invalid);
    expect(s.calls, ['join_buddy_invite']);
    expect(await _pending(), isNull);
  });

  test('an invalid typed code leaves a different waiting code alone', () async {
    await InviteService().storePendingInviteCode('AAAA1111');
    expect((await _Server(() => null).redeem('3F9A21BC')).status, InviteRedeemStatus.invalid);
    expect(await _pending(), 'AAAA1111');
  });

  test('rate limited, offline and any other error keep the waiting code', () async {
    await InviteService().storePendingInviteCode('3F9A21BC');
    for (final (err, want) in <(Object, InviteRedeemStatus)>[
      (const PostgrestException(message: 'too_many_attempts'), InviteRedeemStatus.rateLimited),
      (const SocketException('down'), InviteRedeemStatus.offline),
      (const PostgrestException(message: 'unauthenticated'), InviteRedeemStatus.offline),
    ]) {
      final s = _Server(() => throw err);
      expect((await s.redeem('3F9A21BC')).status, want);
      expect(s.calls, ['join_buddy_invite']);
      expect(await _pending(), '3F9A21BC');
    }
  });
}
