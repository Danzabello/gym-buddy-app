// lib/widgets/friends_page_modern.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../utils/run_once.dart';
import '../services/friend_service.dart';
import '../services/break_day_service.dart';
import '../services/checkin_history_service.dart';
import '../theme/app_theme.dart';
import '../home/buddies_layout.dart';
import '../home/buddies_search.dart';
import '../home/buddies_states.dart';
import 'status_toast.dart';
import '../theme/keeper_colors.dart';
import '../theme/accent_theme_provider.dart';
import 'package:provider/provider.dart';
import 'user_avatar.dart';
import 'profile_view_dialog.dart';
import 'schedule_workout_sheet.dart';
import 'add_buddies_button.dart';
import 'app_header.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/invite_service.dart';
import '../services/team_streak_service.dart';
import '../services/tab_refresh.dart';
import '../services/saved_copy.dart';
import '../services/chat_service.dart';
import '../services/chat_cards.dart' show loadChatCards;
import '../services/coin_service.dart';
import '../utils/app_dates.dart';
import '../utils/hex_color.dart';
import 'package:timezone/timezone.dart' as tz;
import 'buddy_actions.dart';
import 'buddy_chat_row.dart';
import 'buddy_options_sheet.dart';
import 'minute_check.dart';
import 'zero_buddies_view.dart';
import '../pages/add_buddies_page.dart';
import '../pages/chat_thread_page.dart';
import 'tab_keep_alive.dart';

/// Buddy chat is on; set false to hide its nav bar dot and Profile's button.
const kShowChatEntryPoints = true;

class FriendsPageModern extends StatefulWidget {
  const FriendsPageModern({super.key, @visibleForTesting this.now});

  /// The clock for today, the 18:00 at-risk rule and "Messages today".
  final DateTime Function()? now;

  @override
  State<FriendsPageModern> createState() => _FriendsPageModernState();
}

/// Who is in today: my buddies, those I am in with (by buddy id), and those on
/// a break. Whole or not at all, so a failed read never says "not in".
typedef _Today = ({Set<String> inToday, Set<String> meIn, Set<String> onBreak});

class _FriendsPageModernState extends State<FriendsPageModern>
    with AutomaticKeepAliveClientMixin, TabKeepAlive {
  @override
  AppTab get tab => AppTab.friends;

  @override
  void refreshInBackground() => _load(showLoading: false);

  final FriendService _friendService = FriendService();
  final _search = BuddiesSearch();
  final _once = RunOnce();

  @override
  void dispose() {
    _once.dispose();
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _friends = [];
  List<Map<String, dynamic>> _pendingRequests = []; // count only → + badge

  /// Null while it is not known.
  _Today? _today;

  /// The day [_today] is about, in the profile's zone.
  late String _day;
  DateTime _now() => (widget.now ?? DateTime.now)();
  String _localDay() => localDateString(_now(), zone: profileZone);

  /// From 18:00 a streak can be at risk.
  bool get _evening {
    final now = _now(), zone = profileZone;
    return (zone == null ? now : tz.TZDateTime.from(now, zone)).hour >= 18;
  }

  /// As the page was last drawn.
  bool _drawnEvening = false;

  // buddy userId → our shared team streak (rows, order, the named tents)
  Map<String, TeamStreak> _buddyStreaks = {};
  bool _hasCoachMax = false;

  ChatService get _chat => ChatService.session;
  Set<String> _unread = {};
  Map<String, DateTime> _newest = {}; // friendship id → newest message
  Map<String, Color> _ringColors = {}; // user id → equipped ring colour

  bool _isLoading = true;

  /// A load came through, so no friends means none.
  bool _loaded = false;
  bool get _unknown => !_loaded && _friends.isEmpty;

  @override
  void initState() {
    super.initState();
    _day = _localDay();
    _restoreSaved();
    _load();
  }

  /// First paint from the saved copy. Three entries: who my buddies are, what
  /// else the list shows, and today, which is only good on the day it was saved.
  /// A load that finished first wins.
  Future<void> _restoreSaved() async {
    Future<T?> read<T>(String cls, T Function(Map<String, dynamic>) parse, {bool sameDay = false}) =>
        SavedCopy.read(SavedCopy.uid, cls,
            maxAge: kSavedMaxAgeFriends,
            sameDay: sameDay,
            now: _now(),
            parse: (d) => parse(d as Map<String, dynamic>));
    final friends = await read('friends', (m) {
      final friends = [for (final f in m['friends'] as List) Map<String, dynamic>.from(f as Map)];
      if (friends.isEmpty) throw const FormatException('no friends saved');
      return friends;
    });
    if (friends == null) return;
    final more = await read('friends_more', (m) => (
          streaks: {
            for (final e in (m['streaks'] as Map).entries)
              e.key as String: TeamStreak.fromSaved(Map<String, dynamic>.from(e.value as Map)),
          },
          coachMax: m['coachMax'] as bool,
          newest: {
            for (final e in (m['newest'] as Map).entries) e.key as String: DateTime.parse(e.value as String),
          },
          rings: {for (final e in (m['rings'] as Map).entries) e.key as String: Color(e.value as int)},
        ));
    final today = await read<_Today>(
        'friends_today',
        (m) => (
              inToday: Set<String>.from(m['inToday'] as List),
              meIn: Set<String>.from(m['meIn'] as List),
              onBreak: Set<String>.from(m['onBreak'] as List),
            ),
        sameDay: true);
    if (!mounted || _loaded) return;
    setState(() {
      _friends = friends;
      _today = today;
      if (more != null) {
        _buddyStreaks = more.streaks;
        _hasCoachMax = more.coachMax;
        if (_newest.isEmpty) _newest = more.newest;
        if (_ringColors.isEmpty) _ringColors = more.rings;
      }
    });
  }

  /// The load that runs now, if any.
  Future<void>? _running;

  /// Asked for again while one runs: then one more after it, however often.
  bool _again = false;

  /// Counts the loads: one that took too long does not undo a later one.
  int _run = 0;

  /// [showLoading] false (keep-alive refreshes) keeps the list on screen.
  /// A failed read (offline) keeps what is shown, saved copy included, and
  /// the next show retries.
  Future<void> _load({bool showLoading = true}) {
    if (!mounted) return Future.value(); // back from a page after a sign-out
    if (showLoading) setState(() => _isLoading = true);
    if (_running case final running?) {
      _again = true;
      return running;
    }
    return _running = _loadUntilDone();
  }

  Future<void> _loadUntilDone() async {
    do {
      _again = false;
      try {
        await refreshState.track(() => _fetch().timeout(const Duration(seconds: 30)));
      } catch (e) {
        if (kDebugMode) debugPrint('FriendsPage._load: $e');
      }
    } while (_again && mounted);
    _running = null;
    if (mounted) setState(() => _isLoading = false);
  }

  /// Null when [read] failed.
  static Future<T?> _soft<T>(Future<T> read) => read.then<T?>((v) => v, onError: (_) => null);

  Future<void> _fetch() async {
    final run = ++_run;
    final day = _localDay();

    // Two stages: the per-friend reads need the friend ids from the first.
    final (friends, pending, streaks) = await (
      _friendService.getFriends(strict: true),
      _soft(_friendService.getPendingRequests(strict: true)),
      _soft(TeamStreakService().getAllUserStreaks(strict: true)),
    ).wait;

    final friendIds = friends.map((f) => f['id'] as String).toList();
    final (checkedIn, onBreak, _) = await (
      _soft(CheckInHistoryService().friendsCheckedInOn(day, friendIds)),
      // Resolved by the server: each buddy's own local today, as on Home.
      _soft(BreakDayService().usersOnBreakToday(friendIds, strict: true)),
      _loadChat(friendIds),
    ).wait;
    if (!mounted || run != _run) return;

    final me = Supabase.instance.client.auth.currentUser?.id;
    // Each buddy's streak with me; Coach Max is a row of his own.
    final byBuddy = {
      for (final s in streaks ?? const <TeamStreak>[])
        if (!s.isCoachMaxTeam)
          for (final m in s.members)
            if (m.userId != me) m.userId: s,
    };
    bool isIn(TeamStreak s, String? id) => s.todayCheckIns.any((c) => c.userId == id);
    // One answer for the tents and the rows. Null: a read failed, or midnight
    // passed since it was asked.
    final now = _localDay();
    final _Today? today = streaks == null || checkedIn == null || onBreak == null || day != now
        ? null
        : (
            inToday: {
              ...checkedIn,
              for (final e in byBuddy.entries)
                if (isIn(e.value, e.key)) e.key,
            },
            meIn: {
              for (final e in byBuddy.entries)
                if (isIn(e.value, me)) e.key,
            },
            onBreak: onBreak,
          );
    if (day != now) _again = true;
    final known = {for (final f in _friends) f['id'] as String};

    setState(() {
      _friends = friends;
      _pendingRequests = pending ?? _pendingRequests;
      if (streaks != null) {
        _buddyStreaks = byBuddy;
        _hasCoachMax = streaks.any((s) => s.isCoachMaxTeam);
      }
      // A failed read keeps what is shown, but not over midnight, and not with
      // a buddy it was never asked about.
      _today = today ?? (_day == now && known.containsAll(friendIds) ? _today : null);
      _day = now;
      _loaded = true;
    });
    // Nobody, or not everything: retried on the next show (as every visit did
    // before keep-alive). What did not come through is not saved.
    if (friends.isEmpty || today == null) refreshState.failed();
    unawaited(_save(friends, saveMore: streaks != null, today: today));
  }

  /// One after the other: together they must fit the saved copy's limit.
  Future<void> _save(List<Map<String, dynamic>> friends, {required bool saveMore, _Today? today}) async {
    final uid = SavedCopy.uid;
    // The last buddy is gone, or today is no longer known for all of them: not
    // back on a start without internet.
    if (friends.isEmpty) {
      for (final cls in ['friends', 'friends_more', 'friends_today']) {
        await SavedCopy.drop(uid, cls);
      }
      return;
    }
    if (_today == null) await SavedCopy.drop(uid, 'friends_today');
    Future<void> write(String cls, Object data) =>
        SavedCopy.write(uid, cls, data, zone: profileZone, now: _now());
    final more = {
      'streaks': {for (final e in _buddyStreaks.entries) e.key: e.value.toSaved()},
      'coachMax': _hasCoachMax,
      'newest': {for (final e in _newest.entries) e.key: e.value.toIso8601String()},
      'rings': {for (final e in _ringColors.entries) e.key: e.value.toARGB32()},
    };
    await write('friends', {'friends': friends});
    if (saveMore) await write('friends_more', more);
    if (today != null) {
      await write('friends_today', {
        'inToday': today.inToday.toList(),
        'meIn': today.meIn.toList(),
        'onBreak': today.onBreak.toList(),
      });
    }
  }

  /// Every minute on screen, and when the tab comes back into view. Only a new
  /// day asks the server; only a new day and 18:00 redraw.
  void _checkClock() {
    final day = _localDay();
    if (day != _day) {
      setState(() {
        _day = day;
        _today = null;
      });
      _load(showLoading: false);
    } else if (_evening != _drawnEvening) {
      setState(() {});
    }
  }

  /// Chat list extras: unread buddies, newest message per pair, ring colours.
  /// A failed read keeps what is shown.
  Future<void> _loadChat(List<String> buddyIds) async {
    final me = Supabase.instance.client.auth.currentUser?.id;
    final (unread, newest, rings) = await (
      _soft(_chat.loadUnreadBuddyIds()),
      _soft(_chat.loadNewestMessageTimes()),
      _soft(CoinService().getEquippedColorHexForUsers([if (me != null) me, ...buddyIds], strict: true)),
    ).wait;
    if (!mounted) return;
    setState(() {
      _unread = unread ?? _unread;
      _newest = newest ?? _newest;
      if (rings != null) {
        _ringColors = {for (final e in rings.entries) e.key: hexToColor(e.value)};
      }
    });
  }

  void _reloadChat() => _loadChat([for (final f in _friends) f['id'] as String]);

  /// The keyboard does not come along to another tab.
  @override
  void onTabHidden() => _search.focus.unfocus();

  /// Every show of the tab and every resume (not throttled like the refresh).
  @override
  void onTabSettled() {
    if (!_isLoading) _reloadChat();
  }

  Future<void> _shareInviteLink() async {
    HapticFeedback.mediumImpact();
    showClayToast(context, StatusKind.neutral, 'Generating invite link...',
        busy: true, duration: const Duration(seconds: 10));
    final link = await InviteService().createInviteLink();
    if (!mounted || !tabShown) return; // no snackbar or share sheet over another tab
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (link == null) {
      showClayToast(
          context, StatusKind.danger, 'Failed to generate link. Try again!');
      return;
    }
    await SharePlus.instance.share(ShareParams(
      text:
          'Join me on Gym Buddy! We\'ll keep each other accountable and build streaks together.\n\n$link',
      subject: 'Join me on Gym Buddy!',
    ));
  }

  /// Username search and requests: the header's + and the zero-buddies screen.
  void _openAddBuddies() => _once.run(() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AddBuddiesPage(onInvite: _shareInviteLink)),
    );
    _load(); // refresh badge + any new buddies
  });

  // ── Open chat: list row and options sheet both come here. Back on the
  // list, unread (row and nav dot) and the order reload. ──
  Future<void> _openChat(Map<String, dynamic> friend) async {
    HapticFeedback.selectionClick();
    _search.focus.unfocus(); // or back brings the keyboard up again
    final me = Supabase.instance.client.auth.currentUser?.id;
    final id = friend['id'] as String;
    final s = _buddyStreaks[id];
    final today = _today;
    final ringDefault = AppColors.of(context).avatarRing;
    final thread = _chat.open(id); // the page closes it when it goes away
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ChatThreadPage(
          thread: thread,
          buddy: friend,
          avatar: _avatarWidget(friend, 36, _borderColor(friend['avatar_border'] as String?)),
          streak: s?.currentStreak,
          meIn: today?.meIn.contains(id),
          buddyIn: today?.inToday.contains(id),
          meColor: _ringColors[me] ?? ringDefault,
          buddyColor: _ringColors[id] ?? ringDefault,
          userId: me,
          loadCards: () => loadChatCards(
            buddyId: id,
            streakId: s?.id,
            teamId: s?.teamId,
            now: thread.serverNow(),
            zone: profileZone,
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (thread.status == ChatThreadStatus.ended) {
      // Blocked or removed: the buddy, the streak and our workouts are gone,
      // as in removeFriend, so the list itself reloads.
      markStale({AppTab.schedule, AppTab.dashboard, AppTab.friends, AppTab.profile});
      _load(showLoading: false);
    } else {
      _reloadChat();
    }
  }

  // ══════════════════════════════════════════════════════════
  // BUDDY OPTIONS SHEET (long-press)
  // ══════════════════════════════════════════════════════════
  Future<void> _showBuddySheet(Map<String, dynamic> friend) {
    final id = friend['id'] as String;
    final name = friend['display_name'] as String? ?? 'Buddy';
    return showBuddyOptions(
      context,
      name: name,
      avatar: _avatarWidget(friend, 48, _borderColor(friend['avatar_border'] as String?)),
      streak: _buddyStreaks[id]?.currentStreak,
      onMessage: () => _openChat(friend),
      onInvite: () => ScheduleWorkoutSheet.show(
        context,
        buddyId: friend['id'] as String?,
        buddyName: friend['display_name'] as String?,
      ),
      onProfile: () => showDialog<void>(
        context: context,
        builder: (_) => ProfileViewDialog(friendProfile: friend),
      ),
      onRemove: () => removeBuddy(context, id: id, name: name),
    );
  }

  // ══════════════════════════════════════════════════════════
  // MAIN BUILD
  // ══════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    super.build(context); // keep-alive
    context.watch<AccentThemeProvider>(); // a new skin redraws the page
    _drawnEvening = _evening;
    final header = AppHeader(title: 'Buddies', actions: [
      // Searches your own buddies, so not shown without any (board 14).
      if (_friends.isNotEmpty)
        HeaderCircleButton(
          icon: Icons.search,
          tooltip: 'Search buddies',
          onTap: _search.open,
        ),
      AddBuddiesButton(requests: _pendingRequests.length, onTap: _openAddBuddies),
    ]);
    // Accepted buddies only: Coach Max is a team, never a friendship.
    return MinuteCheck(
      tab: tab,
      onCheck: _checkClock,
      child: BuddiesLayout(
        header: header,
        search: _search,
        row: _chatRow,
        trailing: (context) => [
          if (_hasCoachMax)
            CoachMaxChatRow(
              onTap: () => showClayToast(this.context, StatusKind.info, 'Chat with Coach Max is coming soon'),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 0), child: _inviteGhost(context)),
        ],
        emptyPanel: (context) => !_unknown
            ? ZeroBuddiesView(
                requests: _pendingRequests.length,
                onInvite: () => _once.run(_shareInviteLink),
                onAddBuddies: _openAddBuddies,
              )
            : _isLoading
                ? const BuddiesSkeleton()
                : BuddiesLoadFailed(onRetry: _load),
        onRefresh: () => _load(showLoading: false),
        loading: _isLoading && _unknown,
        failed: !_isLoading && _unknown,
        friends: _friends,
        inToday: _today?.inToday,
        checking: _running != null,
        onBreak: _today?.onBreak ?? const {},
        streaks: _buddyStreaks,
        unread: _unread,
        newest: _newest,
        ringColors: _ringColors,
        myId: Supabase.instance.client.auth.currentUser?.id,
        clock: widget.now ?? DateTime.now,
      ),
    );
  }

  /// One row of the chat list. [context] is the panel's.
  Widget _chatRow(BuildContext context, String id, bool recent) {
    final f = _friends.firstWhere((f) => f['id'] == id);
    final me = Supabase.instance.client.auth.currentUser?.id;
    final today = _today;
    final ringDefault = AppColors.of(context).avatarRing;
    final s = _buddyStreaks[id];
    final meIn = today?.meIn.contains(id);
    final buddyIn = today?.inToday.contains(id);
    final onBreak = today?.onBreak.contains(id) ?? false;
    return BuddyChatRow(
      name: f['display_name'] as String? ?? 'Buddy',
      avatar: _avatarWidget(f, 40, _borderColor(f['avatar_border'] as String?)),
      streak: s?.currentStreak,
      meIn: meIn,
      buddyIn: buddyIn,
      meColor: _ringColors[me] ?? ringDefault,
      buddyColor: _ringColors[id] ?? ringDefault,
      unread: _unread.contains(id),
      atRisk: s != null && today != null && _drawnEvening && !(meIn! && buddyIn!) && !onBreak,
      onBreak: onBreak,
      recent: recent,
      onTap: () => _once.run(() => _openChat(f)),
      onLongPress: () {
        HapticFeedback.mediumImpact();
        _search.focus.unfocus();
        _once.run(() async {
          await _showBuddySheet(f);
          _reloadChat();
        });
      },
    );
  }

  // ── Avatar with border ─────────────────────────────────────
  Widget _avatarWidget(
      Map<String, dynamic> friend, double size, Color borderColor) {
    final avatarId = friend['avatar_id'] as String?;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 2.5),
      ),
      child: ClipOval(
        child: UserAvatar(avatarId: avatarId, size: size - 5),
      ),
    );
  }

  Color _borderColor(String? borderKey) {
    final fallback = AppColors.of(context).subtleText.withValues(alpha: 0.4);
    if (borderKey == null) return fallback;
    return borderColors[borderKey] ?? fallback;
  }

  // ── Subtle invite link at list end ─────────────────────────
  Widget _inviteGhost(BuildContext context) {
    final appColors = AppColors.of(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: () => _once.run(_shareInviteLink),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: appColors.cardBorder, width: 1),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.add, size: 18, color: appColors.subtleText),
            const SizedBox(width: 8),
            Text('Invite a buddy',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: appColors.subtleText)),
          ]),
        ),
      ),
    );
  }
}
