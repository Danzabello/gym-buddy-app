import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:play_install_referrer/play_install_referrer.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gym_buddy_app/utils/debug_logger.dart';
import 'dashboard_refresh.dart';

enum InviteRedeemStatus { paired, invalid, rateLimited, offline, malformed }

class InviteRedeemResult {
  final InviteRedeemStatus status;

  /// Set only when [status] is [InviteRedeemStatus.paired].
  final String? inviterId;
  const InviteRedeemResult(this.status, [this.inviterId]);
}

/// [raw] upper-cased, or null unless it is exactly 8 letters and digits.
String? normalizeInviteCode(String raw) {
  final code = raw.trim().toUpperCase();
  return RegExp(r'^[A-Z0-9]{8}$').hasMatch(code) ? code : null;
}

/// The code in a Play install referrer. Only the exact form the invite page
/// sends, `invite_code=` and 8 letters and digits, counts; anything else
/// (organic installs, ad campaigns, extra parameters) is ignored.
String? parseInviteReferrer(String? referrer) {
  final m = RegExp(r'^invite_code=([A-Za-z0-9]{8})$').firstMatch(referrer ?? '');
  return m?.group(1)!.toUpperCase();
}

/// What one preview_buddy_invite or join_buddy_invite answer means for the
/// invite page.
enum InviteSheetState { invite, done, alreadyBuddies, linkDead, couldNotAdd }

/// One server answer: the state and the inviter, as the server read them.
/// The name never comes from a link, which anyone can write.
class InviteAnswer {
  final InviteSheetState state;
  final String? inviterId;
  final String? name;
  final String? avatarId;
  final String? avatarBorder;
  const InviteAnswer(this.state, {this.inviterId, this.name, this.avatarId, this.avatarBorder});
}

/// The pure part: the RPC's return value to a state. NULL is the one answer
/// for a code that will never work (unknown, used, expired, own or blocked);
/// an answer it does not know means "try again".
InviteAnswer inviteAnswerFrom(Object? r) {
  if (r == null) return const InviteAnswer(InviteSheetState.linkDead);
  if (r is! Map) return const InviteAnswer(InviteSheetState.couldNotAdd);
  final state = switch (r['state']) {
    'invite' => InviteSheetState.invite,
    'done' => InviteSheetState.done,
    'already_buddies' => InviteSheetState.alreadyBuddies,
    _ => InviteSheetState.couldNotAdd,
  };
  return InviteAnswer(state,
      inviterId: r['inviter_id'] as String?,
      name: (r['name'] as String?)?.trim(),
      avatarId: r['avatar_id'] as String?,
      avatarBorder: r['avatar_border'] as String?);
}

typedef InviteRpc = Future<Object?> Function(String fn, Map<String, dynamic> params);

class InviteService {
  // A getter, so the SharedPreferences parts work without a Supabase client.
  SupabaseClient get _supabase => Supabase.instance.client;

  static const _pendingInviteKey = 'pending_invite_code';
  static const _referrerCheckedKey = 'install_referrer_checked';

  /// Bumped after a link or the install referrer stores a code, so an open
  /// Home can offer it (the same pattern as NotificationService.tabRequest).
  static final linkArrived = ValueNotifier<int>(0);

  // ─── Generate a new invite code for the current user ───────────────────────
  Future<String?> createInvite() async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return null;

      final code = await _supabase.rpc(
        'create_invite',
        params: {'p_inviter_id': userId},
      );

      return code as String?;
    } catch (e) {
      if (kDebugMode) debugLog('❌ InviteService.createInvite: $e');
      return null;
    }
  }

  // ─── Build the shareable link from a code ──────────────────────────────────
  String buildInviteLink(String code) {
    // Once Firebase Hosting is set up this becomes the App Link domain.
    // For now we use the Supabase Edge Function redirect URL.
    return 'https://jwpbunulswiihkzpjopy.supabase.co/functions/v1/invite-redirect?code=$code';
  }

  // ─── Create invite + return the full shareable link ────────────────────────
  Future<String?> createInviteLink() async {
    final code = await createInvite();
    if (code == null) return null;
    return buildInviteLink(code);
  }

  // ─── The invite page: one server call each ────────────────────────────────
  Future<Object?> _rpc(String fn, Map<String, dynamic> params) =>
      _supabase.rpc(fn, params: params);

  /// Who invited you, for the page (preview_buddy_invite). Any error is
  /// couldNotAdd: the page offers Try again.
  Future<InviteAnswer> previewInvite(String code, {InviteRpc? rpc}) =>
      _ask('preview_buddy_invite', code, rpc);

  /// Accepts the invite and makes the pair in one call (join_buddy_invite).
  Future<InviteAnswer> joinInvite(String code, {InviteRpc? rpc}) =>
      _ask('join_buddy_invite', code, rpc);

  Future<InviteAnswer> _ask(String fn, String code, InviteRpc? rpc) async {
    try {
      return inviteAnswerFrom(await (rpc ?? _rpc)(fn, {'p_code': code}));
    } catch (e) {
      if (kDebugMode) debugLog('⚠️ $fn: $e');
      return const InviteAnswer(InviteSheetState.couldNotAdd);
    }
  }

  // ─── Redeem a code on the buddy step ───────────────────────────────────────
  /// One join_buddy_invite call: it accepts the invite and makes the team and
  /// the friendship together. The caller's user_profiles row must exist first
  /// (they are foreign keys to it). [rpc] is for tests.
  Future<InviteRedeemResult> redeem(String raw, {InviteRpc? rpc}) async {
    final code = normalizeInviteCode(raw);
    if (code == null) return const InviteRedeemResult(InviteRedeemStatus.malformed);
    final Object? r;
    try {
      r = await (rpc ?? _rpc)('join_buddy_invite', {'p_code': code});
    } on PostgrestException catch (e) {
      if (kDebugMode) debugLog('⚠️ join_buddy_invite: ${e.message}');
      return InviteRedeemResult(e.message.contains('too_many_attempts')
          ? InviteRedeemStatus.rateLimited
          : InviteRedeemStatus.offline);
    } catch (e) {
      if (kDebugMode) debugLog('⚠️ join_buddy_invite unreachable: $e');
      return const InviteRedeemResult(InviteRedeemStatus.offline);
    }
    final answer = inviteAnswerFrom(r);
    if (answer.state == InviteSheetState.done ||
        answer.state == InviteSheetState.alreadyBuddies) {
      // Used now, so it can't be redeemed again: drop any stored copy.
      await clearPendingInviteCode();
      markStale({AppTab.dashboard, AppTab.friends, AppTab.profile});
      return InviteRedeemResult(InviteRedeemStatus.paired, answer.inviterId);
    }
    if (answer.state == InviteSheetState.linkDead) {
      // It will never work: don't offer it again.
      await clearPendingCodeIf(code);
      return const InviteRedeemResult(InviteRedeemStatus.invalid);
    }
    return const InviteRedeemResult(InviteRedeemStatus.offline);
  }

  /// display_name is a public column. The name never comes from a link or a
  /// referrer, which anyone can write.
  Future<String> inviterName(String inviterId) async {
    try {
      final row = await _supabase
          .from('user_profiles')
          .select('display_name')
          .eq('id', inviterId)
          .maybeSingle();
      final name = (row?['display_name'] as String?)?.trim();
      return name == null || name.isEmpty ? 'your buddy' : name;
    } catch (_) {
      return 'your buddy';
    }
  }

  // ─── The code waiting for the buddy step or Home ───────────────────────────
  /// From a link: the newest link wins.
  Future<void> storePendingInviteCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingInviteKey, code.toUpperCase());
    if (kDebugMode) debugLog('💾 Stored pending invite code: $code');
  }

  Future<String?> pendingInviteCode() async =>
      (await SharedPreferences.getInstance()).getString(_pendingInviteKey);

  Future<void> clearPendingInviteCode() async =>
      (await SharedPreferences.getInstance()).remove(_pendingInviteKey);

  /// Clears the stored code only if it is still [code]: a newer link that
  /// arrived meanwhile is kept.
  Future<void> clearPendingCodeIf(String code) async {
    if (await pendingInviteCode() == code) await clearPendingInviteCode();
  }

  /// Reads the Play install referrer once per install. The flag is set
  /// before the read, so a failed read is not retried either.
  Future<void> readInstallReferrerOnce(Future<String?> Function() read) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_referrerCheckedKey) == true) return;
    await prefs.setBool(_referrerCheckedKey, true);
    try {
      final code = parseInviteReferrer(await read());
      // A link that already brought a code wins over the referrer.
      if (code != null && prefs.getString(_pendingInviteKey) == null) {
        await storePendingInviteCode(code);
        linkArrived.value++;
      }
    } catch (e) {
      // Sideloaded builds and phones without Play have no referrer.
      if (kDebugMode) debugLog('⚠️ Install referrer: $e');
    }
  }

  static Future<String?> playReferrer() async =>
      (await PlayInstallReferrer.installReferrer
              .timeout(const Duration(seconds: 10)))
          .installReferrer;

  // ─── Links and sign-out, for the whole app run ─────────────────────────────
  static final _links = AppLinks();
  static StreamSubscription<Uri>? _linkSub;

  /// Started once from main(), so it outlives every route. It only stores a
  /// code: the buddy step (unfinished account) or Home's invite page
  /// (finished account) is what uses it.
  static void startListening() {
    if (_linkSub != null) return;
    _links.getInitialLink().then((uri) {
      if (uri != null) storeCodeFromLink(uri);
    }).catchError((Object e) {
      if (kDebugMode) debugLog('❌ Deep link initial: $e');
    });
    _linkSub = _links.uriLinkStream.listen(storeCodeFromLink, onError: (Object e) {
      if (kDebugMode) debugLog('❌ Deep link stream: $e');
    });
    Supabase.instance.client.auth.onAuthStateChange
        .listen((s) => onAuthEvent(s.event), onError: (_) {});
  }

  static Future<void> storeCodeFromLink(Uri uri) async {
    final code = normalizeInviteCode(uri.queryParameters['code'] ?? '');
    if (code == null) {
      if (kDebugMode) debugLog('⚠️ Ignored a link without a valid invite code');
      return;
    }
    await InviteService().storePendingInviteCode(code);
    linkArrived.value++;
  }

  /// A code belongs to whoever was about to sign up, not the next account.
  static Future<void> onAuthEvent(AuthChangeEvent event) async {
    if (event == AuthChangeEvent.signedOut) {
      await InviteService().clearPendingInviteCode();
    }
  }
}
