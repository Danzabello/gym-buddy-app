// lib/widgets/friends_page_modern.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../utils/run_once.dart';
import '../services/friend_service.dart';
import '../services/nudge_service.dart';
import '../services/achievement_service.dart';
import '../services/break_day_service.dart';
import '../services/checkin_history_service.dart';
import '../theme/app_theme.dart';
import 'status_toast.dart';
import '../theme/keeper_colors.dart';
import '../theme/accent_theme_provider.dart';
import 'package:provider/provider.dart';
import 'user_avatar.dart';
import 'profile_view_dialog.dart';
import 'schedule_workout_sheet.dart';
import 'achievement_toast.dart';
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
import 'zero_buddies_view.dart';
import '../pages/chat_thread_page.dart';
import 'tab_keep_alive.dart';

/// Messaging isn't built yet; flip to bring back the chat entry points.
const kShowChatEntryPoints = false;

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
  final _once = RunOnce();
  // A fresh latch per buddy sheet: every option closes the sheet, so one tap
  // per sheet. The page State is reused, so the latch is replaced on each open.
  var _sheetOnce = RunOnce();

  @override
  void dispose() {
    _once.dispose();
    _sheetOnce.dispose();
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

  // buddy userId → our shared team streak (for search-page sublines/sort)
  Map<String, TeamStreak> _buddyStreaks = {};
  bool _hasCoachMax = false;

  // Chat list only (widget.showChat): never read with the flag off.
  ChatService get _chat => ChatService.session;
  Set<String> _unread = {};
  Map<String, DateTime> _newest = {}; // friendship id → newest message
  Map<String, Color> _ringColors = {}; // user id → equipped ring colour

  bool _isLoading = true;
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
    if (saved == null || !mounted || !_isLoading) return;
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
    final appColors = AppColors.of(context);
    final palette = context.read<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: appColors.cardBackground,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20)),
        title: Column(children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.statusWarning.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.warning_amber_rounded,
                color: palette.statusWarning, size: 28),
          ),
          const SizedBox(height: 12),
          Text('Remove Buddy?',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface)),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Are you sure you want to remove $friendName?',
                textAlign: TextAlign.center,
                style: TextStyle(color: appColors.subtleText)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.statusDanger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: palette.statusDanger.withValues(alpha: 0.2),
                    width: 0.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.info_outline,
                        size: 15, color: palette.statusDanger),
                    const SizedBox(width: 6),
                    Text('This will:',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                            fontSize: 13)),
                  ]),
                  const SizedBox(height: 8),
                  _consequenceRow(Icons.timeline, 'Delete your shared streak'),
                  const SizedBox(height: 5),
                  _consequenceRow(
                      Icons.person_remove, 'Remove them from buddies'),
                  const SizedBox(height: 5),
                  _consequenceRow(Icons.history, 'Delete workout history'),
                ],
              ),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          Row(children: [
            Expanded(
              child: GestureDetector(
                onTap: () => Navigator.pop(context, false),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: appColors.cardBorder, width: 0.5),
                  ),
                  child: Center(
                      child: Text('Cancel',
                          style: TextStyle(
                              color: appColors.subtleText,
                              fontWeight: FontWeight.w600))),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: () => Navigator.pop(context, true),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: palette.statusDanger,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                      child: Text('Remove',
                          style: TextStyle(
                              color: AppColors.of(context).readableForeground(palette.statusDanger),
                              fontWeight: FontWeight.w800))),
                ),
              ),
            ),
          ]),
        ],
      ),
    );

    if (confirmed != true) return;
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

  Widget _consequenceRow(IconData icon, String text) {
    final danger = context.read<AccentThemeProvider>().palette.statusDanger;
    return Row(children: [
      Icon(icon, size: 14, color: danger),
      const SizedBox(width: 8),
      Expanded(
          child: Text(text,
              style: TextStyle(fontSize: 12, color: danger))),
    ]);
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
      MaterialPageRoute(builder: (_) => const _AddBuddiesPage()),
    );
    _load(); // refresh badge + any new buddies
  });

  // ── Open chat: list row, options sheet and search all come here. Back on
  // the list, unread (row and nav dot) and the order reload. ──
  Future<void> _openChat(Map<String, dynamic> friend) async {
    HapticFeedback.selectionClick();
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
    _sheetOnce.dispose();
    _sheetOnce = RunOnce();
    final appColors = AppColors.of(context);
    final palette = context.read<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final id = friend['id'] as String;
    final name = friend['display_name'] as String? ?? 'Buddy';
    final checkedIn = _checkedInToday.contains(id);
    final chipRole =
        checkedIn ? appColors.successGreen : palette.statusWarning;
    final chipFill = appColors.tint(chipRole);
    final borderColor = _borderColor(friend['avatar_border'] as String?);

    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: appColors.cardBackground,
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(20)),
          border: Border.all(color: appColors.cardBorder, width: 0.5),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                  color: appColors.divider,
                  borderRadius: BorderRadius.circular(2)),
            ),
            // User row
            Row(children: [
              _avatarWidget(friend, 44, borderColor),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: cs.onSurface)),
                    Text(
                        friend['fitness_level']?.toString().toUpperCase() ?? 'BEGINNER',
                        style: TextStyle(
                            fontSize: 11,
                            color: appColors.subtleText)),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  // Both chips tinted against the sheet's cardBackground so the
                  // pair stays symmetrical; the flat 12%/25% fills they replace
                  // measured ~1.1-1.3:1 and read as no container at all.
                  color: chipFill,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: chipRole, width: 0.5),
                ),
                child: Text(
                  checkedIn ? '✓ Checked in' : 'Not checked in',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: appColors.readableForeground(chipFill)),
                ),
              ),
            ]),
            const SizedBox(height: 20),
            // Action rows
            if (kShowChatEntryPoints) ...[
              _sheetAction(
                icon: Icons.chat_bubble_outline,
                iconBg: palette.statusInfo.withValues(alpha: 0.12),
                iconColor: palette.statusInfo,
                label: 'Message',
                subtitle: 'Open your chat',
                onTap: () {
                  Navigator.pop(context);
                  _openChat(friend);
                },
                appColors: appColors,
                cs: cs,
              ),
              _sheetDivider(appColors),
            ],
            _sheetAction(
              icon: Icons.fitness_center_outlined,
              iconBg: appColors.streakOrange.withValues(alpha: 0.12),
              iconColor: appColors.streakOrange,
              label: 'Invite to workout',
              subtitle: 'Schedule a session together',
              onTap: () {
                Navigator.pop(context);
                return ScheduleWorkoutSheet.show(
                  context,
                  buddyId: friend['id'] as String?,
                  buddyName: friend['display_name'] as String?,
                );
              },
              appColors: appColors,
              cs: cs,
            ),
            _sheetDivider(appColors),
            _sheetAction(
              icon: Icons.person_outline,
              iconBg: appColors.secondaryAccent.withValues(alpha: 0.12),
              iconColor: appColors.secondaryAccent,
              label: 'View profile',
              subtitle: 'Stats, achievements & history',
              onTap: () {
                Navigator.pop(context);
                return showDialog(
                  context: context,
                  builder: (_) =>
                      ProfileViewDialog(friendProfile: friend),
                );
              },
              appColors: appColors,
              cs: cs,
            ),
            _sheetDivider(appColors),
            _sheetAction(
              icon: Icons.person_remove_outlined,
              iconBg: palette.statusDanger.withValues(alpha: 0.10),
              iconColor: palette.statusDanger,
              label: 'Remove buddy',
              subtitle: 'Deletes your shared streak',
              labelColor: palette.statusDanger,
              onTap: () {
                Navigator.pop(context);
                return _removeFriend(id, name);
              },
              appColors: appColors,
              cs: cs,
            ),
          ],
        ),
      ),
    );
  }

  Widget _sheetAction({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required String subtitle,
    required FutureOr<void> Function()? onTap,
    required AppColors appColors,
    required ColorScheme cs,
    Color? labelColor,
    bool disabled = false,
  }) {
    return GestureDetector(
      onTap: disabled || onTap == null ? null : () => _sheetOnce.latch(onTap),
      child: Opacity(
        opacity: disabled ? 0.45 : 1.0,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                  color: iconBg, borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: iconColor, size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: labelColor ?? cs.onSurface)),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 11, color: appColors.subtleText)),
                ],
              ),
            ),
            Icon(Icons.chevron_right,
                color: disabled
                    ? Colors.transparent
                    : appColors.subtleText,
                size: 18),
          ]),
        ),
      ),
    );
  }

  Widget _sheetDivider(AppColors appColors) =>
      Divider(height: 1, color: appColors.divider);

  // ══════════════════════════════════════════════════════════
  // MAIN BUILD
  // ══════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    super.build(context); // keep-alive
    final palette = context.watch<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AppHeader(title: 'Buddies', actions: [
            // Searches your own buddies, so not shown without any (board 14).
            if (widget.showChat && _friends.isNotEmpty)
              HeaderCircleButton(
                icon: Icons.search,
                tooltip: 'Search buddies',
                onTap: () => _once.run(() async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => _SearchBuddiesPage(
                            friends: _friends,
                            streaks: _buddyStreaks,
                            onOpenChat: _openChat)),
                  );
                  _reloadChat();
                }),
              ),
            // Add + requests (badge = pending count)
            Stack(
              clipBehavior: Clip.none,
              children: [
                HeaderCircleButton(
                  icon: Icons.person_add_outlined,
                  tooltip: 'Add buddies & requests',
                  onTap: _openAddBuddies,
                ),
                if (_pendingRequests.isNotEmpty)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      constraints:
                          const BoxConstraints(minWidth: 16, minHeight: 16),
                      decoration: BoxDecoration(
                        color: palette.statusDanger,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Theme.of(context).scaffoldBackgroundColor,
                            width: 1.5),
                      ),
                      child: Center(
                        child: Text('${_pendingRequests.length}',
                            style: TextStyle(
                                color: AppColors.of(context)
                                    .readableForeground(palette.statusDanger),
                                fontSize: 9,
                                fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
              ],
            ),
          ]),
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: cs.primary))
                : RefreshIndicator(
                    onRefresh: _load,
                    color: cs.primary,
                    child: _buildBuddiesFeed(),
                  ),
          ),
        ]),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // BUDDIES FEED — activity feed layout
  // ══════════════════════════════════════════════════════════
  Widget _buildBuddiesFeed() {
    if (widget.showChat) {
      // Accepted buddies only: Coach Max is a team, never a friendship.
      return _friends.isEmpty
          ? ZeroBuddiesView(
              requests: _pendingRequests.length,
              onInvite: () => _once.run(_shareInviteLink),
              onAddBuddies: _openAddBuddies,
            )
          : _buildChatList();
    }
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
          child: _inviteGhost(),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════
  // CHAT LIST (board 15, flag on): one list, newest message first, pairs with
  // no message after in today's order, Coach Max last.
  // ══════════════════════════════════════════════════════════
  Widget _buildChatList() {
    final me = Supabase.instance.client.auth.currentUser?.id;
    final now = widget.now?.call() ?? DateTime.now();
    final zone = profileZone;
    final evening = (zone == null ? now : tz.TZDateTime.from(now, zone)).hour >= 18;
    final dayAgo = now.subtract(chatLifetime);
    DateTime? newest(Map<String, dynamic> f) {
      final t = _newest[f['friendship_id']];
      return t != null && t.isAfter(dayAgo) ? t : null;
    }

    final order = [..._notCheckedInFriends, ..._checkedInFriends];
    final talked = [for (final f in order) if (newest(f) != null) f];
    // Ties keep today's order (List.sort is not stable).
    talked.sort((a, b) {
      final c = newest(b)!.compareTo(newest(a)!);
      return c != 0 ? c : order.indexOf(a) - order.indexOf(b);
    });
    final rows = [...talked, for (final f in order) if (newest(f) == null) f];
    final ringDefault = AppColors.of(context).avatarRing;

    Widget row(Map<String, dynamic> f) {
      final id = f['id'] as String;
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
        messagesToday: newest(f) != null,
        atRisk: s != null && evening && !(meIn && buddyIn) && !onBreak,
        onBreak: onBreak,
        onTap: () => _once.run(() => _openChat(f)),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          _once.run(() async {
            await _showBuddySheet(f);
            _reloadChat();
          });
        },
      );
    }

    return ListView(
      padding: EdgeInsets.only(
        top: 12,
        bottom: 20 + 62 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        for (final f in rows) row(f),
        if (_hasCoachMax)
          CoachMaxChatRow(
            onTap: () => showClayToast(context, StatusKind.info, 'Chat with Coach Max is coming soon'),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: _inviteGhost(),
        ),
      ],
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
  Widget _inviteGhost() {
    final appColors = AppColors.of(context);
    return GestureDetector(
      onTap: () => _once.run(_shareInviteLink),
      child: Container(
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

// ════════════════════════════════════════════════════════════
// SEARCH BUDDIES PAGE — find one of your buddies and message
// them. Reached via the search icon on the buddies header.
// ════════════════════════════════════════════════════════════
class _SearchBuddiesPage extends StatefulWidget {
  final List<Map<String, dynamic>> friends;
  final Map<String, TeamStreak> streaks;
  final Future<void> Function(Map<String, dynamic> friend) onOpenChat;
  const _SearchBuddiesPage(
      {required this.friends,
      required this.streaks,
      required this.onOpenChat});

  @override
  State<_SearchBuddiesPage> createState() => _SearchBuddiesPageState();
}

class _SearchBuddiesPageState extends State<_SearchBuddiesPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _matches {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.friends;
    return widget.friends.where((f) {
      final name = (f['display_name'] as String? ?? '').toLowerCase();
      final user = (f['username'] as String? ?? '').toLowerCase();
      return name.contains(q) || user.contains(q);
    }).toList();
  }

  Color _borderColor(String? key) {
    final fallback = AppColors.of(context).subtleText.withValues(alpha: 0.4);
    if (key == null) return fallback;
    return borderColors[key] ?? fallback;
  }

  Widget _avatarWidget(
      Map<String, dynamic> friend, double size, Color borderColor) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 2.5),
      ),
      child: ClipOval(
        child: UserAvatar(avatarId: friend['avatar_id'], size: size - 5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appColors = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final matches = _matches;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        // P2 Leftovers_Small 5: card surface, cream title.
        backgroundColor: appColors.cardBackground,
        foregroundColor: cs.onSurface,
        surfaceTintColor: appColors.cardBackground,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: appColors.clayBg)),
        title: const Text('Message a buddy',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // Search field
          Container(
            decoration: BoxDecoration(
              color: appColors.cardBackground,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: appColors.cardBorder, width: 0.5),
            ),
            child: TextField(
              controller: _searchController,
              autofocus: true,
              style: TextStyle(color: cs.onSurface, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Search your buddies...',
                hintStyle:
                    TextStyle(color: appColors.subtleText, fontSize: 14),
                prefixIcon: Icon(Icons.search,
                    color: appColors.subtleText, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear,
                            color: appColors.subtleText, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 14),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(height: 14),

          if (widget.friends.isEmpty)
            _hint(appColors, cs, Icons.group_outlined, 'No buddies yet',
                'Add buddies with the + button first')
          else if (matches.isEmpty)
            _hint(appColors, cs, Icons.search_off, 'No buddy matches',
                '"${_query.trim()}" isn\'t in your buddies')
          else if (_query.trim().isNotEmpty)
            ...matches.map((f) => _row(f, appColors, cs))
          else
            ..._sectioned(appColors, cs),
        ],
      ),
    );
  }

  // Buddies grouped: top streaks pinned as "Best buddies", rest below.
  List<Widget> _sectioned(AppColors appColors, ColorScheme cs) {
    final withStreak = widget.friends
        .where((f) => (_streakOf(f)?.currentStreak ?? 0) > 0)
        .toList()
      ..sort((a, b) =>
          _streakOf(b)!.currentStreak.compareTo(_streakOf(a)!.currentStreak));

    final best = withStreak.take(3).toList();
    final bestIds = best.map((f) => f['id']).toSet();
    final rest =
        widget.friends.where((f) => !bestIds.contains(f['id'])).toList();
    final topId = best.isNotEmpty ? best.first['id'] : null;

    final out = <Widget>[];
    if (best.isNotEmpty) {
      out.add(_sectionLabel('BEST BUDDIES', appColors.warn, appColors,
          icon: Icons.star_rounded));
      out.addAll(best
          .map((f) => _row(f, appColors, cs, isTop: f['id'] == topId)));
    }
    if (rest.isNotEmpty) {
      out.add(_sectionLabel(best.isEmpty ? 'YOUR BUDDIES' : 'ALL BUDDIES',
          appColors.subtleText, appColors));
      out.addAll(rest.map((f) => _row(f, appColors, cs)));
    }
    return out;
  }

  TeamStreak? _streakOf(Map<String, dynamic> friend) =>
      widget.streaks[friend['id'] as String];

  String? _lastTogether(TeamStreak? s) {
    final d = s?.lastWorkoutDate ?? s?.lastInteractionAt;
    if (d == null) return null;
    final days = DateTime.now().difference(d).inDays;
    if (days <= 0) return 'today';
    if (days == 1) return 'yesterday';
    if (days < 7) return '${days}d ago';
    final weeks = (days / 7).floor();
    return weeks == 1 ? '1w ago' : '${weeks}w ago';
  }

  Widget _sectionLabel(String text, Color color, AppColors appColors,
      {IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
      child: Row(children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
        ],
        Text(text,
            style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: color)),
        const SizedBox(width: 8),
        Expanded(child: Container(height: 0.5, color: appColors.divider)),
      ]),
    );
  }

  Widget _row(Map<String, dynamic> friend, AppColors appColors,
      ColorScheme cs,
      {bool isTop = false}) {
    final name = friend['display_name'] as String? ?? 'Buddy';
    final username = friend['username'] as String?;
    final streak = _streakOf(friend);
    final palette = context.watch<AccentThemeProvider>().palette;
    final borderColor = isTop
        ? AppColors.of(context).warn
        : _borderColor(friend['avatar_border'] as String?);

    Widget subline;
    if (streak != null && streak.currentStreak > 0) {
      subline = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.local_fire_department_rounded,
              size: 13, color: appColors.warn),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              isTop
                  ? '${streak.currentStreak}-day streak · top buddy'
                  : '${streak.currentStreak}-day streak',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: appColors.streakOrange),
            ),
          ),
        ],
      );
    } else {
      final ago = _lastTogether(streak);
      if (ago != null) {
        subline = Text('Trained together $ago',
            style: TextStyle(fontSize: 11, color: appColors.subtleText));
      } else if (username != null) {
        subline = Text('@$username',
            style: TextStyle(fontSize: 11, color: appColors.subtleText));
      } else {
        subline = const SizedBox.shrink();
      }
    }

    return GestureDetector(
      onTap: () => widget.onOpenChat(friend),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: appColors.cardBackground,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: appColors.cardBorder, width: 0.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _avatarWidget(friend, 40, borderColor),
                if (isTop)
                  Positioned(
                    top: -9,
                    right: -8,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: appColors.claySurface,
                        border: Border.all(color: appColors.warn, width: 1.5),
                      ),
                      child: Icon(Icons.workspace_premium_rounded,
                          size: 13, color: appColors.warn),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface)),
                  const SizedBox(height: 2),
                  subline,
                ],
              ),
            ),
            Icon(Icons.chat_bubble_outline,
                size: 18, color: palette.statusInfo),
          ]),
        ),
      ),
    );
  }

  Widget _hint(AppColors appColors, ColorScheme cs, IconData icon,
      String title, String sub) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 50, 12, 12),
      child: Column(children: [
        Icon(icon, size: 52, color: appColors.subtleText),
        const SizedBox(height: 14),
        Text(title,
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: cs.onSurface)),
        const SizedBox(height: 6),
        Text(sub,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: appColors.subtleText)),
      ]),
    );
  }
}

// ════════════════════════════════════════════════════════════
// ADD BUDDIES PAGE — search for new users + handle requests
// Reached via the + button on the buddies header.
// ════════════════════════════════════════════════════════════
class _AddBuddiesPage extends StatefulWidget {
  const _AddBuddiesPage();

  @override
  State<_AddBuddiesPage> createState() => _AddBuddiesPageState();
}

class _AddBuddiesPageState extends State<_AddBuddiesPage> {
  final FriendService _friendService = FriendService();
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _pendingRequests = [];
  List<Map<String, dynamic>> _searchResults = [];

  bool _isLoading = true;
  bool _isSearching = false;
  String? _sendingRequestTo;
  String? _processingRequestId;
  final _once = RunOnce();

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  @override
  void dispose() {
    _once.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadRequests() async {
    final pending = await _friendService.getPendingRequests();
    if (!mounted) return;
    setState(() {
      _pendingRequests = pending;
      _isLoading = false;
    });
  }

  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }
    setState(() => _isSearching = true);
    final results = await _friendService.searchUsers(query);
    if (!mounted) return;
    setState(() {
      _searchResults = results;
      _isSearching = false;
    });
  }

  Future<void> _sendFriendRequest(String friendId, String displayName) async {
    setState(() => _sendingRequestTo = friendId);
    final result = await _friendService.sendFriendRequest(friendId);
    if (!mounted) return;
    setState(() => _sendingRequestTo = null);

    switch (result) {
      case FriendRequestResult.sent:
        HapticFeedback.mediumImpact();
        showClayToast(context, StatusKind.success, 'Buddy request sent.',
            icon: Icons.check_circle);
        _searchController.clear();
        setState(() => _searchResults = []);
        final results =
            await AchievementService().checkConnectorAchievement();
        if (mounted) AchievementToast.show(context, results);
        break;
      case FriendRequestResult.alreadyFriends:
        showClayToast(context, StatusKind.neutral, "You're already buddies with $displayName");
        break;
      case FriendRequestResult.requestPending:
        showClayToast(context, StatusKind.neutral, 'Request already sent — waiting on them');
        break;
      case FriendRequestResult.theyRequestedYou:
        showClayToast(context, StatusKind.neutral, 'They already requested you — check your requests');
        break;
      case FriendRequestResult.notSignedIn:
        showClayToast(context, StatusKind.neutral, 'Sign in again to add buddies');
        break;
      case FriendRequestResult.tooManyRequests:
        showClayToast(context, StatusKind.neutral, 'Too many requests. Try again later.');
        break;
      case FriendRequestResult.error:
        // Distinct from the informational cases above: this one means the
        // request did not land and retrying is worthwhile.
        showClayToast(
            context, StatusKind.danger, 'Couldn\'t send request — try again');
        break;
    }
  }

  Future<void> _acceptRequest(String requestId) async {
    setState(() => _processingRequestId = requestId);
    final success = await _friendService.acceptFriendRequest(requestId);
    if (!mounted) return;
    setState(() => _processingRequestId = null);

    if (success) {
      HapticFeedback.heavyImpact();
      showClayToast(context, StatusKind.success, 'Buddy added.',
          icon: Icons.celebration);
      await _loadRequests();
      final results =
          await AchievementService().checkSocialAchievements();
      if (mounted) AchievementToast.show(context, results);
    }
  }

  Future<void> _declineRequest(String requestId) async {
    final appColors = AppColors.of(context);
    final palette = context.read<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: appColors.cardBackground,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20)),
        title:
            Text('Decline request', style: TextStyle(color: cs.onSurface)),
        content: Text(
            'Are you sure you want to decline this buddy request?',
            style: TextStyle(color: appColors.subtleText)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel',
                style: TextStyle(color: appColors.subtleText)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Decline',
                style: TextStyle(color: palette.statusDanger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _processingRequestId = requestId);
    await _friendService.declineFriendRequest(requestId);
    if (!mounted) return;
    setState(() => _processingRequestId = null);
    _loadRequests();
  }

  @override
  Widget build(BuildContext context) {
    final appColors = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final searching = _searchController.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        // Inherits transparent bg + foreground from appBarTheme
        elevation: 0,
        title: const Text('Add buddies',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: cs.primary))
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                // ── Search-for-new-users field ──
                Container(
                  decoration: BoxDecoration(
                    color: appColors.cardBackground,
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: appColors.cardBorder, width: 0.5),
                  ),
                  child: TextField(
                    controller: _searchController,
                    style: TextStyle(color: cs.onSurface, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search by username...',
                      hintStyle: TextStyle(
                          color: appColors.subtleText, fontSize: 14),
                      prefixIcon: Icon(Icons.search,
                          color: appColors.subtleText, size: 20),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.clear,
                                  color: appColors.subtleText, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchResults = []);
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                    onChanged: (v) {
                      setState(() {});
                      _searchUsers(v);
                    },
                  ),
                ),
                const SizedBox(height: 14),

                // ── Searching → results; else → requests ──
                if (searching) ...[
                  if (_isSearching)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                          child: CircularProgressIndicator(
                              color: cs.primary)),
                    )
                  else if (_searchResults.isNotEmpty)
                    ..._searchResults.map(_searchResultCard)
                  else
                    _noResults(appColors, cs),
                ] else ...[
                  _requestsHeader(appColors, cs),
                  const SizedBox(height: 8),
                  if (_pendingRequests.isEmpty)
                    _emptyRequests(appColors, cs)
                  else
                    ..._pendingRequests.map(_requestCard),
                ],
              ],
            ),
    );
  }

  Widget _requestsHeader(AppColors appColors, ColorScheme cs) {
    return Row(children: [
      Text('Buddy requests',
          style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: cs.onSurface)),
      const SizedBox(width: 8),
      if (_pendingRequests.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
              color: appColors.streakOrange,
              borderRadius: BorderRadius.circular(10)),
          child: Text('${_pendingRequests.length}',
              style: TextStyle(
                  color: AppColors.of(context).readableForeground(appColors.streakOrange),
                  fontSize: 11,
                  fontWeight: FontWeight.w800)),
        ),
    ]);
  }

  Widget _searchResultCard(Map<String, dynamic> user) {
    final appColors = AppColors.of(context);
    final palette = context.watch<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final isSending = _sendingRequestTo == user['id'];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: appColors.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: appColors.cardBorder, width: 0.5),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.all(12),
        leading: UserAvatar(avatarId: user['avatar_id'], size: 48),
        title: Text(user['display_name'] ?? 'Unknown',
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
                fontSize: 14)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('@${user['username'] ?? 'unknown'}',
                style: TextStyle(
                    fontSize: 12,
                    color: palette.statusInfo,
                    fontWeight: FontWeight.w500)),
            Text(
                user['fitness_level']?.toString().toUpperCase() ??
                    'BEGINNER',
                style: TextStyle(
                    fontSize: 11, color: appColors.subtleText)),
          ],
        ),
        trailing: isSending
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: cs.primary))
            : GestureDetector(
                onTap: () => _once.run(() => _sendFriendRequest(
                    user['id'], user['display_name'] ?? 'them')),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: cs.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.person_add,
                          size: 14,
                          color: appColors.readableForeground(cs.primary)),
                      const SizedBox(width: 5),
                      Text('Add',
                          style: TextStyle(
                              fontSize: 12,
                              color: appColors.readableForeground(cs.primary),
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _requestCard(Map<String, dynamic> request) {
    final appColors = AppColors.of(context);
    final palette = context.watch<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final profile = request['user_profiles'];
    final isProcessing = _processingRequestId == request['id'];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: appColors.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: appColors.streakOrange.withValues(alpha: 0.25), width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          Row(children: [
            UserAvatar(avatarId: profile?['avatar_id'], size: 50),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(profile?['display_name'] ?? 'Unknown',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: cs.onSurface)),
                  const SizedBox(height: 3),
                  Text('Wants to be your gym buddy',
                      style: TextStyle(
                          fontSize: 12, color: appColors.subtleText)),
                ],
              ),
            ),
          ]),
          const SizedBox(height: 14),
          if (isProcessing)
            Center(child: CircularProgressIndicator(color: cs.primary))
          else
            Row(children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => _once.run(() => _acceptRequest(request['id'])),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: appColors.successGreen,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check, size: 15, color: AppColors.of(context).readableForeground(appColors.successGreen)),
                        SizedBox(width: 5),
                        Text('Accept',
                            style: TextStyle(
                                color: AppColors.of(context).readableForeground(appColors.successGreen),
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () => _once.run(() => _declineRequest(request['id'])),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: palette.statusDanger, width: 0.5),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.close,
                            size: 15, color: palette.statusDanger),
                        const SizedBox(width: 5),
                        Text('Decline',
                            style: TextStyle(
                                color: palette.statusDanger,
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ),
            ]),
        ]),
      ),
    );
  }

  Widget _noResults(AppColors appColors, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 40, 12, 12),
      child: Column(
        children: [
          Icon(Icons.search_off, size: 56, color: appColors.subtleText),
          const SizedBox(height: 14),
          Text('No user found',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface)),
          const SizedBox(height: 6),
          Text('"${_searchController.text.trim()}" doesn\'t exist',
              textAlign: TextAlign.center,
              style: TextStyle(color: appColors.subtleText)),
          const SizedBox(height: 4),
          Text('Search by exact username',
              style: TextStyle(fontSize: 12, color: appColors.subtleText)),
        ],
      ),
    );
  }

  Widget _emptyRequests(AppColors appColors, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 40, 12, 12),
      child: Column(
        children: [
          Icon(Icons.inbox, size: 56, color: appColors.subtleText),
          const SizedBox(height: 14),
          Text('No Pending Requests',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface)),
          const SizedBox(height: 6),
          Text('Search above to add a buddy',
              style: TextStyle(fontSize: 13, color: appColors.subtleText)),
        ],
      ),
    );
  }
}