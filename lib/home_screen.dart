import 'dart:async';
import 'package:gym_buddy_app/login_screen.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'services/dashboard_refresh.dart';
import 'widgets/tab_keep_alive.dart';
import 'services/friend_service.dart';
import 'services/workout_service.dart';
import 'services/team_streak_service.dart';
import 'widgets/skeleton_box.dart';
import 'widgets/ai_disclosure_tag.dart';
import 'widgets/avatars/animated_coach_max.dart';
import 'widgets/avatars/coach_max_circle.dart';
import 'widgets/quiet_close_button.dart';
import 'package:flutter/services.dart';
import 'widgets/user_avatar.dart';
import 'services/team_sync_service.dart';
import 'package:flutter/foundation.dart';
import 'services/break_day_service.dart';
import 'services/checkin_history_service.dart';
import 'widgets/friends_page_modern.dart';
import 'widgets/buddy_invite_sheet.dart';
import 'services/invite_service.dart';
import 'widgets/buddy_chat_row.dart' show UnreadDot;
import 'services/chat_service.dart';
import 'pages/schedule_page.dart';
import 'pages/workout_page.dart';
import 'services/handshake_service.dart';
import 'widgets/custom_streak_selector.dart';
import 'widgets/buddy_profile_sheet.dart';
import 'services/nickname_service.dart';
import 'widgets/schedule_workout_sheet.dart';
import 'widgets/workout_checkin_sheet.dart';
import 'services/workout_history_service.dart';
import 'widgets/workout_selection_modal.dart';
import 'pages/notification_settings_page.dart';
import 'pages/shop_page.dart';
import 'pages/coin_history_page.dart';
import 'pages/notice_screens.dart';
import 'pages/workout_history_page.dart';
import 'pages/account_page.dart';
import 'pages/chat_settings_page.dart';
import 'pages/wardrobe/wardrobe_page.dart';
import 'pages/help_support_page.dart';
import 'services/coin_service.dart';
import 'widgets/profile_backdrop.dart';
import 'services/level_service.dart';
import 'services/saved_copy.dart';
import 'services/economy_sync.dart';
import 'widgets/header_motion.dart';
import 'widgets/app_header.dart';
import 'package:flutter/semantics.dart';
import 'pages/achievements_page.dart' as achievements_page;
import 'widgets/achievement_toast.dart';
import 'services/achievement_service.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'theme/app_theme.dart';
import 'widgets/status_toast.dart';
import 'home/break_sheet.dart';
import 'home/buddy_wheel.dart';
import 'home/check_in_button.dart';
import 'home/climb_button.dart';
import 'home/climb_filter_sheet.dart';
import 'home/climb_sheet.dart';
import 'home/coach_box.dart';
import 'home/face_flight.dart';
import 'home/home_sheet.dart';
import 'home/home_skeleton.dart';
import 'home/mountain_scene.dart';
import 'home/name_plate.dart';
import 'home/on_break_sheet.dart';
import 'home/scene_colors.dart';
import 'home/star_list.dart';
import 'home/streak_number.dart';
import 'home/week_calendar.dart';
import 'home/workout_box.dart';
import 'theme/tier_style.dart';
import 'theme/accent_theme_provider.dart';
import 'data/coach_tips.dart';
import 'home/dashboard_clock.dart';
import 'home/auto_checkin.dart';
import 'home/header_seed.dart';
import 'services/auth_service.dart';
import 'services/notification_service.dart';
import 'pages/notifications_page.dart';
import 'widgets/live_event_toast.dart';
import 'widgets/workout_celebration.dart';
import 'package:gym_buddy_app/utils/debug_logger.dart';
import 'package:gym_buddy_app/utils/hex_color.dart';
import 'package:gym_buddy_app/utils/app_dates.dart';
import 'package:gym_buddy_app/utils/run_once.dart';
import 'package:gym_buddy_app/utils/network_error.dart';
import 'package:gym_buddy_app/utils/crash_report.dart';

part 'home/all_streaks_dialog.dart';
part 'home/capped_count.dart';
part 'home/dashboard_page.dart';
part 'home/home_climb.dart';
part 'home/home_shell.dart';
part 'home/logout_button.dart';
part 'home/nav_bar.dart';
part 'home/profile_page.dart';
part 'home/weekly_plan_dialog.dart';
part 'home/streak_sort.dart';


/// Second line of the buddy check-in banner. Only when the viewer is already
/// in does the buddy's check-in complete the pair; otherwise it is their turn.
@visibleForTesting
String checkInBannerSubtitle({required bool viewerCheckedIn}) => viewerCheckedIn
    ? 'Your streak is safe today'
    : 'Your turn to check in';

// Pure profile helpers, top-level so test/profile_helpers_test.dart can pin them.
@visibleForTesting
String formatYear(String? dateStr) {
  if (dateStr == null) return '2025';
  try { return '${DateTime.parse(dateStr).year}'; } catch (_) { return '2025'; }
}

/// Who climbs with me: the four filters, in the order the filter sheet shows
/// them. Saved to user_profiles.preferred_streak_sort by `.name`. A saved value
/// that is not one of these ("bestAllTime", "mostRecent", null or anything
/// else) reads as [highestCurrent].
enum StreakSortMode {
  highestCurrent, // the default
  mostWorkouts,
  favorites, // the buddies I starred
  custom, // the user's own order, set in the Custom picker
}

extension StreakSortModeExtension on StreakSortMode {
  String get displayName => switch (this) {
        StreakSortMode.highestCurrent => 'Highest Streak',
        StreakSortMode.mostWorkouts => 'Most Workouts',
        StreakSortMode.favorites => 'Favorites',
        StreakSortMode.custom => 'Custom',
      };

  String get description => switch (this) {
        StreakSortMode.highestCurrent => 'Longest streak right now',
        StreakSortMode.mostWorkouts => 'Most workouts together',
        StreakSortMode.favorites => 'Buddies you starred',
        StreakSortMode.custom => 'Pick your own $kWheelFriendSlots',
      };
}

/// Friends-only, ordered by [mode]. Coach Max is always excluded — it is an
/// AI buddy, not a rankable streak. Top-level so both the dashboard and the
/// profile page order the streak list identically.
/// Time left before the streak-breaking deadline — the end of [now]'s day in
/// [now]'s own zone — or null while it's still before [cutoffHour] there.
/// Cutoff and deadline are both local to that zone, never UTC: the buddy's own
/// local midnight is the boundary reconcile_stale_streaks judges them against,
/// so a UTC frame quoted anyone far from UTC a deadline hours off their real
/// one. Absolute-time arithmetic, so a night that springs forward is 23h.
/// A plain [DateTime] is judged by the device's calendar.
Duration? dangerRemainingAt(DateTime now, {int cutoffHour = 18}) {
  if (now.hour < cutoffHour) return null;
  final midnight = now is tz.TZDateTime
      ? tz.TZDateTime(now.location, now.year, now.month, now.day + 1)
      : DateTime(now.year, now.month, now.day + 1);
  return midnight.difference(now);
}

/// The countdown on Home's nameplate. [mine] and [buddys] are the time now in
/// each one's own zone, null for whoever does not need to check in today (in
/// already, on a break, or Coach Max). With both missing the sooner midnight
/// counts, and that one's window is always the first to open.
Duration? streakTimeLeft({required int streak, DateTime? mine, DateTime? buddys}) {
  if (streak <= 0) return null;
  final left = [?mine, ?buddys].map(dangerRemainingAt).nonNulls;
  return left.isEmpty ? null : left.reduce((a, b) => a < b ? a : b);
}

/// Streak milestones and their celebration names. One source for both the
/// feed's milestone events and the "next milestone" card, so the two
/// can't drift apart.
const kStreakMilestones = <int, String>{
  1: 'First Check-in',
  3: 'Building Momentum',
  7: 'On Fire',
  14: 'Two Weeks',
  30: 'Diamond Status',
  50: 'Unstoppable',
  100: 'Legend',
  365: 'Immortal',
};

/// The milestone [current] is working toward, and how far along it is —
/// [progress] is 0.0 at the previous milestone and 1.0 at the next. Null once
/// every milestone is behind it.
({int target, String name, double progress, int toGo})? getNextMilestone(
    int current) {
  final target =
      kStreakMilestones.keys.firstWhere((m) => m > current, orElse: () => -1);
  if (target < 0) return null;
  final previous =
      kStreakMilestones.keys.lastWhere((m) => m <= current, orElse: () => 0);
  return (
    target: target,
    name: kStreakMilestones[target]!,
    progress: ((current - previous) / (target - previous)).clamp(0.0, 1.0),
    toGo: target - current,
  );
}

/// The first row and the bar of Home's calendar card, for the streak in the
/// ring; null at the "Add buddy" place.
({String name, String line, double progress}) calendarMilestone(int? streak) {
  if (streak == null) {
    return (name: 'No streak yet', line: 'Your week still counts', progress: 0);
  }
  final next = getNextMilestone(streak);
  if (next == null) {
    return (name: kStreakMilestones.values.last, line: 'Every milestone reached', progress: 1);
  }
  return (
    name: next.name,
    line: '${next.toGo} ${next.toGo == 1 ? 'day' : 'days'} to go',
    progress: next.progress,
  );
}

/// Everybody but Coach Max in the order of [mode]. Equal ones keep the order
/// they came in; so does everybody with Custom. Favorites puts the starred
/// ones first and drops nobody: who is on the wheel is [wheelBuddies].
List<TeamStreak> sortStreaks(List<TeamStreak> streaks, StreakSortMode mode) {
  final buddies = streaks.where((s) => !s.isCoachMaxTeam).toList();
  int byStreak(TeamStreak a, TeamStreak b) => b.currentStreak.compareTo(a.currentStreak);
  final compare = switch (mode) {
    StreakSortMode.highestCurrent => byStreak,
    StreakSortMode.mostWorkouts => (TeamStreak a, TeamStreak b) =>
        b.totalWorkouts.compareTo(a.totalWorkouts),
    StreakSortMode.favorites => (TeamStreak a, TeamStreak b) => a.isFavorite == b.isFavorite
        ? byStreak(a, b)
        : a.isFavorite
            ? -1
            : 1,
    StreakSortMode.custom => null,
  };
  // Not List.sort, which may reorder equal ones.
  if (compare != null) mergeSort(buddies, compare: compare);
  return buddies;
}


/// Brand gradient, fixed per CLAUDE.md. Coach Max's identity depends on it, so
/// it is deliberately NOT an accent token — it must not shift with the skin.
