import 'dart:async';

import 'package:flutter/material.dart';
import '../utils/run_once.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../theme/app_theme.dart';
import 'status_toast.dart';
import 'streak_badge.dart';
import 'user_avatar.dart';
import 'workout_history_sheet.dart';
import 'quick_schedule_sheet.dart';

class BuddyProfileSheet extends StatefulWidget {
  final String buddyDisplayName;
  final String buddyUsername;
  final String buddyAvatarId;
  final String buddyUserId;
  final int currentStreak;
  final int bestStreak;
  final int totalWorkouts;
  final DateTime? memberSince;
  final String? nickname;
  final VoidCallback? onNicknameChanged;

  /// The buddy's equipped ring colour (null: the accent).
  final Color? buddyRingColor;

  const BuddyProfileSheet({
    super.key,
    required this.buddyDisplayName,
    required this.buddyUsername,
    required this.buddyAvatarId,
    required this.buddyUserId,
    required this.currentStreak,
    required this.bestStreak,
    required this.totalWorkouts,
    this.memberSince,
    this.nickname,
    this.onNicknameChanged,
    this.buddyRingColor,
  });

  static Future<void> show(
    BuildContext context, {
    required String buddyDisplayName,
    required String buddyUsername,
    required String buddyAvatarId,
    required String buddyUserId,
    required int currentStreak,
    required int bestStreak,
    required int totalWorkouts,
    DateTime? memberSince,
    String? nickname,
    VoidCallback? onNicknameChanged,
    Color? buddyRingColor,
  }) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => BuddyProfileSheet(
        buddyDisplayName: buddyDisplayName,
        buddyUsername: buddyUsername,
        buddyAvatarId: buddyAvatarId,
        buddyUserId: buddyUserId,
        currentStreak: currentStreak,
        bestStreak: bestStreak,
        totalWorkouts: totalWorkouts,
        memberSince: memberSince,
        nickname: nickname,
        onNicknameChanged: onNicknameChanged,
        buddyRingColor: buddyRingColor,
      ),
    );
  }

  @override
  State<BuddyProfileSheet> createState() => _BuddyProfileSheetState();
}

class _BuddyProfileSheetState extends State<BuddyProfileSheet> {
  String? _currentNickname;

  @override
  void initState() {
    super.initState();
    _currentNickname = widget.nickname;
  }

  final _once = RunOnce();

  @override
  void dispose() {
    _once.dispose();
    super.dispose();
  }

  Future<void> _showSetNicknameDialog() async {
    var input = _currentNickname ?? '';

    final newNickname = await showDialog<String?>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.edit_rounded, color: Theme.of(context).colorScheme.primary, size: 24),
            const SizedBox(width: 12),
            const Text('Set Nickname'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Give ${widget.buddyDisplayName} a custom nickname that only you can see.',
              style: TextStyle(fontSize: 14, color: AppColors.of(context).subtleText),
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: input,
              onChanged: (v) => input = v,
              autofocus: false,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Nickname',
                hintText: 'e.g., Gym Bro, Mike',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                prefixIcon: const Icon(Icons.person_outline),
              ),
              onFieldSubmitted: (value) => Navigator.pop(context, value),
            ),
            const SizedBox(height: 8),
            Text(
              'Leave empty to use their display name',
              style: TextStyle(fontSize: 12, color: AppColors.of(context).subtleText),
            ),
          ],
        ),
        actions: [
          if (_currentNickname != null && _currentNickname!.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              style: TextButton.styleFrom(foregroundColor: AppColors.of(context).danger),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, input),
            style: ElevatedButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (newNickname != null) {
      await _saveNickname(newNickname.isEmpty ? null : newNickname);
    }
  }

  Future<void> _saveNickname(String? nickname) async {
    try {
      final currentUserId = Supabase.instance.client.auth.currentUser?.id;
      if (currentUserId == null) return;

      if (nickname == null || nickname.isEmpty) {
        await Supabase.instance.client
            .from('friend_nicknames')
            .delete()
            .eq('user_id', currentUserId)
            .eq('friend_id', widget.buddyUserId);
        setState(() => _currentNickname = null);
        if (mounted) {
          showClayToast(context, StatusKind.neutral, 'Nickname removed',
              icon: Icons.backspace_rounded);
        }
      } else {
        await Supabase.instance.client.from('friend_nicknames').upsert({
          'user_id': currentUserId,
          'friend_id': widget.buddyUserId,
          'nickname': nickname,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'user_id, friend_id');
        setState(() => _currentNickname = nickname);
        if (mounted) {
          showClayToast(
              context, StatusKind.success, 'Nickname set to "$nickname"');
        }
      }
      widget.onNicknameChanged?.call();
    } catch (e) {
      if (mounted) {
        showClayToast(context, StatusKind.danger,
            'Could not save the nickname. Try again.');
      }
    }
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.clayBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: c.claySurfaceLight)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: c.claySurfaceLight,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),
          _buildProfileHeader(c),
          const SizedBox(height: 20),
          _buildStatsRow(c),
          const SizedBox(height: 16),
          _buildActionsSection(c),
          SizedBox(height: MediaQuery.of(context).padding.bottom + 16),
        ],
      ),
    );
  }

  Widget _buildProfileHeader(AppColors c) {
    final cs = Theme.of(context).colorScheme;
    final ring = widget.buddyRingColor ?? cs.primary;
    final since = widget.memberSince;
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              key: const ValueKey('buddyRing'),
              width: 108,
              height: 108,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.cardBackground,
                border: Border.all(color: ring, width: 3),
                boxShadow: [
                  BoxShadow(color: ring.withValues(alpha: 0.33), blurRadius: 22),
                ],
              ),
              child: UserAvatar(
                avatarId: widget.buddyAvatarId,
                name: widget.buddyDisplayName,
                size: 96,
              ),
            ),
            if (widget.currentStreak > 0)
              Positioned(
                right: -14,
                bottom: -12,
                child: StreakBadge.flame(
                  key: const ValueKey('buddyFlame'),
                  streak: widget.currentStreak,
                  size: 34,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          _currentNickname ?? widget.buddyDisplayName,
          style: TextStyle(
              fontSize: 23, fontWeight: FontWeight.w900, color: cs.onSurface),
        ),
        const SizedBox(height: 1),
        Text(
          '@${widget.buddyUsername}',
          style: TextStyle(
              fontSize: 14.5, fontWeight: FontWeight.w800, color: c.info),
        ),
        if (since != null) ...[
          const SizedBox(height: 3),
          Text(
            'Buddy since ${_months[since.month - 1]} ${since.year}',
            key: const ValueKey('buddySince'),
            style: TextStyle(fontSize: 11.5, color: c.subtleText),
          ),
        ],
      ],
    );
  }

  Widget _buildStatsRow(AppColors c) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          _statTile(Icons.emoji_events_rounded, cs.primary,
              '${widget.bestStreak}', 'Best streak', c),
          const SizedBox(width: 8),
          _statTile(Icons.fitness_center_rounded, c.info,
              '${widget.totalWorkouts}', 'Workouts', c),
        ],
      ),
    );
  }

  Widget _statTile(
      IconData icon, Color tint, String value, String label, AppColors c) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: c.cardBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.claySurface),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: tint),
            const SizedBox(height: 2),
            Text(value,
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                    color: Theme.of(context).colorScheme.onSurface)),
            Text(label, style: TextStyle(fontSize: 10.5, color: c.subtleText)),
          ],
        ),
      ),
    );
  }

  Widget _buildActionsSection(AppColors c) {
    final rows = <Widget>[
      _buildActionTile(
        icon: Icons.edit_rounded,
        title: _currentNickname != null ? 'Change nickname' : 'Set a nickname',
        subtitle: _currentNickname != null
            ? 'Currently "$_currentNickname"'
            : 'Only you see it',
        onTap: _showSetNicknameDialog,
        c: c,
      ),
      _buildActionTile(
        icon: Icons.history_rounded,
        title: 'Workout history',
        subtitle: 'Everything you have done together',
        onTap: () {
          Navigator.pop(context);
          return WorkoutHistorySheet.show(
            context,
            buddyUserId: widget.buddyUserId,
            buddyDisplayName: widget.buddyDisplayName,
            buddyAvatarId: widget.buddyAvatarId,
          );
        },
        c: c,
      ),
      _buildActionTile(
        icon: Icons.event_rounded,
        title: 'Schedule a workout',
        onTap: () {
          Navigator.pop(context);
          return QuickScheduleSheet.show(
            context,
            buddyUserId: widget.buddyUserId,
            buddyDisplayName: widget.buddyDisplayName,
          );
        },
        c: c,
      ),
    ];
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 18),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.clayBg),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.clayBg),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required FutureOr<void> Function() onTap,
    required AppColors c,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _once.run(() {
          HapticFeedback.selectionClick();
          return onTap();
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.clayBg,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 20, color: cs.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: cs.onSurface)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(subtitle,
                          style:
                              TextStyle(fontSize: 11.5, color: c.subtleText)),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 20, color: c.claySurfaceLight),
            ],
          ),
        ),
      ),
    );
  }
}
