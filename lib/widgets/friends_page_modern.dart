// lib/widgets/friends_page_modern.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../utils/run_once.dart';
import '../services/friend_service.dart';
import '../services/nudge_service.dart';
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
import '../utils/hex_color.dart';
import 'package:timezone/timezone.dart' as tz;
import 'buddy_chat_row.dart';
import 'buddy_options_sheet.dart';
import 'zero_buddies_view.dart';
import '../pages/add_buddies_page.dart';
import '../pages/chat_thread_page.dart';
import 'tab_keep_alive.dart';

/// Buddy chat is on; set false to hide the chat entry points.
const kShowChatEntryPoints = true;

class FriendsPageModern extends StatefulWidget {
  const FriendsPageModern({
    super.key,
    @visibleForTesting this.showChat = kShowChatEntryPoints,
    @visibleForTesting this.now,
  });

  /// The chat list (board 15). Tests set it; the app uses the flag.
  final bool showChat;

  /// The clock for the 18:00 at-risk rule and "Messages today".
  final DateTime Function()? now;

  @override
  State<FriendsPageModern> createState() => _FriendsPageModernState();
}

class _FriendsPageModernState extends State<FriendsPageModern>
    with AutomaticKeepAliveClientMixin, TabKeepAlive {
  @override
  AppTab get tab => AppTab.friends;

  @override
  void refreshInBackground() => _load(showLoading: false);

  final FriendService _friendService = FriendService();
  final NudgeService _nudgeService = NudgeService();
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

  // Which friend IDs have been checked in today
  Set<String> _checkedInToday = {};
  // Which friend IDs are on an uncancelled break for THEIR local today
  // (server-resolved via are_on_break_today; non-partners resolve to false)
  Set<String> _onBreakToday = {};
  // Which friend IDs have already been nudged today
  Set<String> _nudgedToday = {};
  // Friend IDs currently being nudged (loading state)
  final Set<String> _nudging = {};

  // buddy userId → our shared team streak (rows, order, the named tents)
  Map<String, TeamStreak> _buddyStreaks = {};
  bool _hasCoachMax = false;

  // Chat list only (widget.showChat): never read with the flag off.
  ChatService get _chat => ChatService.session;
  Set<String> _unread = {};
  Map<String, DateTime> _newest = {}; // friendship id → newest message
  Map<String, Color> _ringColors = {}; // user id → equipped ring colour

  bool _isLoading = true;

  /// A load came through, so no friends means none.
  bool _loaded = false;
  bool get _unknown => !_loaded && _friends.isEmpty;
  String? _removingFriendId;

  @override
  void initState() {
    super.initState();
    _restoreSaved();
    _load();
  }

  /// First paint from the saved copy (same local day only: the page groups
  /// friends by today's check-in). A load that finished first wins.
  Future<void> _restoreSaved() async {
    final saved = await SavedCopy.read<Map<String, dynamic>>(
      SavedCopy.uid,
      'friends',
      maxAge: kSavedMaxAgeFriends,
      sameDay: true,
      parse: (d) {
        final m = d as Map<String, dynamic>;
        final friends = [
          for (final f in m['friends'] as List) Map<String, dynamic>.from(f as Map),
        ];
        if (friends.isEmpty) throw const FormatException('no friends saved');
        return {
          'friends': friends,
          'checkedIn': Set<String>.from(m['checkedIn'] as List),
          'onBreak': Set<String>.from(m['onBreak'] as List),
          'nudged': Set<String>.from(m['nudged'] as List),
        };
      },
    );
    if (saved == null || !mounted || _loaded) return;
    setState(() {
      _friends = saved['friends'] as List<Map<String, dynamic>>;
      _checkedInToday = saved['checkedIn'] as Set<String>;
      _onBreakToday = saved['onBreak'] as Set<String>;
      _nudgedToday = saved['nudged'] as Set<String>;
      _isLoading = false;
    });
  }

  /// [showLoading] false (keep-alive refreshes) keeps the list on screen.
  /// A failed read (offline) keeps what is shown, saved copy included, and
  /// the next show retries.
  Future<void> _load({bool showLoading = true}) async {
    try {
      await _fetch(showLoading);
    } catch (e) {
      if (kDebugMode) debugPrint('FriendsPage._load: $e');
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetch(bool showLoading) => refreshState.track(() async {
    if (showLoading) setState(() => _isLoading = true);

    // Two stages: the per-friend reads need the friend ids from the first.
    final (friends, pending, (buddyStreaks, hasCoachMax)) = await (
      _friendService.getFriends(strict: true),
      _friendService.getPendingRequests(),
      _loadBuddyStreaks(),
    ).wait;

    final friendIds = friends.map((f) => f['id'] as String).toList();
    final (checkedIn, nudged, onBreak, _) = await (
      _getCheckedInToday(friendIds),
      _nudgeService.getNudgedTodaySet(friendIds),
      _getOnBreakToday(friendIds),
      _loadChat(friendIds),
    ).wait;

    if (!mounted) return;
    setState(() {
      _friends = friends;
      _pendingRequests = pending;
      _checkedInToday = checkedIn;
      _onBreakToday = onBreak;
      _nudgedToday = nudged;
      _buddyStreaks = buddyStreaks;
      _hasCoachMax = hasCoachMax;
      _isLoading = false;
      _loaded = true;
    });
    // An empty list is retried on the next show (as every visit did before
    // keep-alive); it is not saved.
    if (friends.isEmpty) {
      refreshState.failed();
    } else {
      unawaited(SavedCopy.write(SavedCopy.uid, 'friends', {
        'friends': friends,
        'checkedIn': checkedIn.toList(),
        'onBreak': onBreak.toList(),
        'nudged': nudged.toList(),
      }, zone: profileZone));
    }
  });

  // Map each buddy's userId → our shared team streak (skips Coach Max).
  // Reuses the dashboard's service — no new query or FriendService change.
  // The bool: the user has a Coach Max team (his row in the chat list).
  Future<(Map<String, TeamStreak>, bool)> _loadBuddyStreaks() async {
    try {
      final me = Supabase.instance.client.auth.currentUser?.id;
      final streaks = await TeamStreakService().getAllUserStreaks();
      final map = <String, TeamStreak>{};
      var coach = false;
      for (final s in streaks) {
        if (s.isCoachMaxTeam) {
          coach = true;
          continue;
        }
        for (final m in s.members) {
          if (m.userId != me) map[m.userId] = s;
        }
      }
      return (map, coach);
    } catch (_) {
      return (<String, TeamStreak>{}, false);
    }
  }

  /// Chat list extras: unread buddies, newest message per pair, ring colours.
  /// Nothing with the flag off. A failed read keeps what is shown.
  Future<void> _loadChat(List<String> buddyIds) async {
    if (!widget.showChat) return;
    final me = Supabase.instance.client.auth.currentUser?.id;
    Future<T?> soft<T>(Future<T> f) => f.then<T?>((v) => v, onError: (_) => null);
    final (unread, newest, rings) = await (
      soft(_chat.loadUnreadBuddyIds()),
      soft(_chat.loadNewestMessageTimes()),
      soft(CoinService().getEquippedColorHexForUsers([if (me != null) me, ...buddyIds], strict: true)),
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

  Future<Set<String>> _getCheckedInToday(List<String> friendIds) async {
    if (friendIds.isEmpty) return {};
    try {
      final now = DateTime.now();
      final today =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      return await CheckInHistoryService().friendsCheckedInOn(today, friendIds);
    } catch (_) {
      return {};
    }
  }

  // Break status is resolved server-side (are_on_break_today RPC) so each
  // buddy's own local "today" applies, same as the dashboard carousel.
  // No badge on failure — decoration only.
  Future<Set<String>> _getOnBreakToday(List<String> friendIds) =>
      BreakDayService().usersOnBreakToday(friendIds);

  // ── Separated buddy lists ─────────────────────────────────
  List<Map<String, dynamic>> get _checkedInFriends =>
      _friends.where((f) => _checkedInToday.contains(f['id'])).toList();

  List<Map<String, dynamic>> get _notCheckedInFriends =>
      _friends.where((f) => !_checkedInToday.contains(f['id'])).toList();

  // ── Nudge ─────────────────────────────────────────────────
  Future<void> _nudge(Map<String, dynamic> friend) async {
    final id = friend['id'] as String;
    final name = friend['display_name'] as String? ?? 'your buddy';

    if (_nudging.contains(id)) return;
    setState(() => _nudging.add(id));

    final result = await _nudgeService.sendNudge(
      targetUserId: id,
      targetDisplayName: name,
    );

    if (!mounted) return;
    setState(() {
      _nudging.remove(id);
      if (result == NudgeResult.sent) _nudgedToday.add(id);
    });

    if (!mounted || !tabShown) return; // no snackbar over another tab

    switch (result) {
      case NudgeResult.sent:
        HapticFeedback.mediumImpact();
        showClayToast(context, StatusKind.success, 'Nudge sent to $name.');
        break;
      case NudgeResult.alreadySent:
        showClayToast(context, StatusKind.neutral, 'Already nudged $name today');
        break;
      case NudgeResult.tooEarly:
        showClayToast(
            context, StatusKind.warn, 'Too early to nudge — try after 10am');
        break;
      case NudgeResult.error:
        showClayToast(context, StatusKind.danger, 'Failed to send nudge');
        break;
    }
  }

  Future<void> _removeFriend(
      String friendId, String friendName) async {
    if (!await confirmRemoveBuddy(context, friendName) || !mounted) return;
    setState(() => _removingFriendId = friendId);
    final removed = await _friendService.removeFriend(friendId);
    if (!mounted) return;
    setState(() => _removingFriendId = null);
    await _load();
    if (!mounted || !tabShown) return;
    if (removed) {
      showClayToast(context, StatusKind.success, 'Removed $friendName');
    } else {
      showClayToast(context, StatusKind.danger, "Couldn't remove $friendName. Please try again.");
    }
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
          meIn: s?.todayCheckIns.any((c) => c.userId == me) ?? false,
          buddyIn: s?.todayCheckIns.any((c) => c.userId == id) ?? false,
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
      // Blocked or removed: the buddy and the streak are gone, as in
      // removeFriend, so the list itself reloads.
      markStale({AppTab.dashboard, AppTab.friends, AppTab.profile});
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
      onMessage: kShowChatEntryPoints ? () => _openChat(friend) : null,
      onInvite: () => ScheduleWorkoutSheet.show(
        context,
        buddyId: friend['id'] as String?,
        buddyName: friend['display_name'] as String?,
      ),
      onProfile: () => showDialog<void>(
        context: context,
        builder: (_) => ProfileViewDialog(friendProfile: friend),
      ),
      onRemove: () => _removeFriend(id, name),
    );
  }

  // ══════════════════════════════════════════════════════════
  // MAIN BUILD
  // ══════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    super.build(context); // keep-alive
    context.watch<AccentThemeProvider>(); // a new skin redraws the page
    final header = AppHeader(title: 'Buddies', actions: [
      // Searches your own buddies, so not shown without any (board 14).
      if (widget.showChat && _friends.isNotEmpty)
        HeaderCircleButton(
          icon: Icons.search,
          tooltip: 'Search buddies',
          onTap: _search.open,
        ),
      AddBuddiesButton(requests: _pendingRequests.length, onTap: _openAddBuddies),
    ]);
    if (widget.showChat) {
      // Accepted buddies only: Coach Max is a team, never a friendship.
      return BuddiesLayout(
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
        inToday: _checkedInToday,
        onBreak: _onBreakToday,
        streaks: _buddyStreaks,
        unread: _unread,
        newest: _newest,
        ringColors: _ringColors,
        myId: Supabase.instance.client.auth.currentUser?.id,
        clock: widget.now ?? DateTime.now,
      );
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Expanded(
              child: _isLoading
                  ? Center(child: CircularProgressIndicator(color: Theme.of(context).colorScheme.primary))
                  : RefreshIndicator(
                      onRefresh: _load,
                      color: Theme.of(context).colorScheme.primary,
                      child: _buildBuddiesFeed(context),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // BUDDIES FEED — activity feed layout
  // ══════════════════════════════════════════════════════════
  Widget _buildBuddiesFeed(BuildContext context) {
    if (_friends.isEmpty) return _buildEmptyBuddies();
    final appColors = AppColors.of(context);

    final checkedIn = _checkedInFriends;
    final notChecked = _notCheckedInFriends;

    return ListView(
      // The nav bar floats over the body (extendBody), so
      // reserve its height or the last card hides under it.
      padding: EdgeInsets.only(
        bottom: 20 + 62 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        // ── Summary tiles ──────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(children: [
            Expanded(
                child: _summaryTile(
              value: '${_checkedInFriends.length} / ${_friends.length}',
              label: 'Checked in today',
              color: appColors.successGreen,
            )),
          ]),
        ),

        // ── Not checked in section (at-risk first) ─────────
        if (notChecked.isNotEmpty) ...[
          _sectionDivider('Not checked in yet', context),
          ...notChecked.map((f) => _buddyCard(f, dimmed: true)),
        ],

        // ── Checked in section ─────────────────────────────
        if (checkedIn.isNotEmpty) ...[
          _sectionDivider('Checked in today', context),
          ...checkedIn.map((f) => _buddyCard(f, dimmed: false)),
        ],

        // ── Ghost invite link ──────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: _inviteGhost(context),
        ),
      ],
    );
  }

  /// One row of the chat list. [context] is the panel's.
  Widget _chatRow(BuildContext context, String id, bool recent) {
    final f = _friends.firstWhere((f) => f['id'] == id);
    final me = Supabase.instance.client.auth.currentUser?.id;
    final now = widget.now?.call() ?? DateTime.now();
    final zone = profileZone;
    final evening = (zone == null ? now : tz.TZDateTime.from(now, zone)).hour >= 18;
    final ringDefault = AppColors.of(context).avatarRing;
    final s = _buddyStreaks[id];
    final meIn = s?.todayCheckIns.any((c) => c.userId == me) ?? false;
    final buddyIn = s?.todayCheckIns.any((c) => c.userId == id) ?? false;
    final onBreak = _onBreakToday.contains(id);
    return BuddyChatRow(
      name: f['display_name'] as String? ?? 'Buddy',
      avatar: _avatarWidget(f, 40, _borderColor(f['avatar_border'] as String?)),
      streak: s?.currentStreak,
      meIn: meIn,
      buddyIn: buddyIn,
      meColor: _ringColors[me] ?? ringDefault,
      buddyColor: _ringColors[id] ?? ringDefault,
      unread: _unread.contains(id),
      atRisk: s != null && evening && !(meIn && buddyIn) && !onBreak,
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

  Widget _summaryTile({
    required String value,
    required String label,
    required Color color,
  }) {
    final appColors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: appColors.cardBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: appColors.cardBorder, width: 0.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value,
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: color)),
        const SizedBox(height: 2),
        Text(label.toUpperCase(),
            style: TextStyle(
                fontSize: 8,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: appColors.subtleText)),
      ]),
    );
  }

  Widget _sectionDivider(String label, BuildContext context) {
    final appColors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Row(children: [
        Expanded(child: Container(height: 0.5, color: appColors.divider)),
        const SizedBox(width: 8),
        Text(label.toUpperCase(),
            style: TextStyle(
                fontSize: 8,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: appColors.subtleText)),
        const SizedBox(width: 8),
        Expanded(child: Container(height: 0.5, color: appColors.divider)),
      ]),
    );
  }

  Widget _buddyCard(Map<String, dynamic> friend,
      {required bool dimmed}) {
    final appColors = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final id = friend['id'] as String;
    final name = friend['display_name'] as String? ?? 'Buddy';
    final isRemoving = _removingFriendId == id;
    final borderColor = _borderColor(friend['avatar_border'] as String?);
    final hasNudged = _nudgedToday.contains(id);
    final isNudging = _nudging.contains(id);
    final onBreak = _onBreakToday.contains(id);

    // Chip precedence: checked-in wins, then break, then at-risk.
    // "Streak at risk" on someone whose streak is protected is misleading.
    final Color chipBg = !dimmed
        ? appColors.streakOrange.withValues(alpha: 0.12)
        : onBreak
            ? cs.primary.withValues(alpha: 0.12)
            : appColors.sectionBackground;
    final Color chipBorderColor = !dimmed
        ? appColors.streakOrange.withValues(alpha: 0.2)
        : onBreak
            ? cs.primary.withValues(alpha: 0.2)
            : appColors.cardBorder;
    final Color chipTextColor = !dimmed
        ? appColors.streakOrange
        : onBreak
            ? cs.primary
            : appColors.subtleText;
    final String chipLabel =
        !dimmed ? 'On streak' : (onBreak ? 'On break' : 'Streak at risk');

    return Opacity(
      opacity: dimmed ? 0.5 : 1.0,
      child: GestureDetector(
        onTap: kShowChatEntryPoints ? () => _openChat(friend) : null,
        onLongPress: () {
          HapticFeedback.mediumImpact();
          _once.run(() => _showBuddySheet(friend));
        },
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          decoration: BoxDecoration(
            color: appColors.cardBackground,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: appColors.cardBorder, width: 0.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              _avatarWidget(friend, 40, borderColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                        child: Text(name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface)),
                      ),
                      if (onBreak) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.shield, size: 11, color: cs.primary),
                      ],
                    ]),
                    const SizedBox(height: 2),
                    Text(
                      dimmed ? 'Not checked in today' : 'Checked in today',
                      style: TextStyle(
                          fontSize: 9, color: appColors.subtleText),
                    ),
                    const SizedBox(height: 4),
                    // streak pill — extend getFriends() to include streak
                    // data later to show real numbers here
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: chipBg,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                            color: chipBorderColor, width: 0.5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            chipLabel,
                            style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                                color: chipTextColor),
                          ),
                          if (!dimmed) ...[
                            const SizedBox(width: 3),
                            Icon(Icons.local_fire_department_rounded,
                                size: 12, color: appColors.warn),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Nudge button (only for not-checked-in)
              if (dimmed) ...[
                const SizedBox(width: 8),
                isRemoving
                    ? SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: cs.primary))
                    : GestureDetector(
                        onTap: isNudging || hasNudged
                            ? null
                            : () => _nudge(friend),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: hasNudged
                                ? cs.primary.withValues(alpha: 0.12)
                                : appColors.streakOrange
                                    .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: hasNudged
                                    ? cs.primary.withValues(alpha: 0.45)
                                    : appColors.streakOrange
                                        .withValues(alpha: 0.55)),
                          ),
                          child: Center(
                            child: isNudging
                                ? SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: appColors.streakOrange))
                                : Icon(
                                    hasNudged
                                        ? Icons.check_circle_rounded
                                        : Icons.notifications_rounded,
                                    size: 18,
                                    color: hasNudged
                                        ? cs.primary
                                        : appColors.streakOrange,
                                  ),
                          ),
                        ),
                      ),
              ] else ...[
                const SizedBox(width: 8),
                Icon(Icons.chevron_right,
                    color: appColors.subtleText, size: 18),
              ],
            ]),
          ),
        ),
      ),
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
    return GestureDetector(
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
    );
  }

  // ══════════════════════════════════════════════════════════
  // EMPTY STATE
  // ══════════════════════════════════════════════════════════
  Widget _buildEmptyBuddies() {
    final appColors = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    return ListView(
      // ListView so RefreshIndicator pull-to-refresh still works
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.6,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(26),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: [appColors.claySurfaceLight, appColors.claySurface],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: cs.primary.withValues(alpha: 0.6), width: 2),
                    ),
                    child: Icon(Icons.group_add_rounded,
                        size: 52, color: cs.primary),
                  ),
                  const SizedBox(height: 20),
                  Text('No Gym Buddies Yet',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: cs.onSurface)),
                  const SizedBox(height: 10),
                  Text(
                    'Tap the + button to find buddies,\nor invite someone who isn\'t on the app yet!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 14,
                        color: appColors.subtleText,
                        height: 1.5),
                  ),
                  const SizedBox(height: 28),
                  _inviteButton(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _inviteButton() {
    final appColors = AppColors.of(context);
    final onCta = appColors.readableForeground(appColors.streakOrange);
    return GestureDetector(
      onTap: () => _once.run(_shareInviteLink),
      child: Container(
        decoration: BoxDecoration(
          color: appColors.streakOrange,
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 28),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.link, color: onCta, size: 18),
            const SizedBox(width: 8),
            Text('Invite a Buddy',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: onCta)),
          ],
        ),
      ),
    );
  }
}
