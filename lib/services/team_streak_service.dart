import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'break_day_service.dart';
import 'coach_max_service.dart';
import 'workout_history_service.dart';
import 'economy_sync.dart';
import 'dart:async' show StreamController, unawaited;
import 'achievement_service.dart';
import 'package:gym_buddy_app/utils/debug_logger.dart';
import 'package:gym_buddy_app/utils/app_dates.dart';
import 'dashboard_refresh.dart';

/// The local day (`YYYY-MM-DD`) of each check-in of mine that the server has
/// credited, sent as soon as that is known: before the follow-up reads, which
/// can take long or fail on a weak connection.
final creditedDays = StreamController<String>.broadcast(sync: true);



// ============================================
// MODEL CLASSES (moved outside service)
// ============================================

/// Represents a team member
class TeamMember {
  final String userId;
  final String displayName;
  final String? username;
  final bool isCoachMax;
  final String? avatarId;

  TeamMember({
    required this.userId,
    required this.displayName,
    this.username,
    required this.isCoachMax,
    this.avatarId,
  });

  /// The saved copy's form (SavedCopy), read back by [fromSaved].
  Map<String, dynamic> toSaved() => {
        'user_id': userId,
        'display_name': displayName,
        'username': username,
        'is_coach_max': isCoachMax,
        'avatar_id': avatarId,
      };

  factory TeamMember.fromSaved(Map<String, dynamic> m) => TeamMember(
        userId: m['user_id'] as String,
        displayName: m['display_name'] as String,
        username: m['username'] as String?,
        isCoachMax: m['is_coach_max'] as bool,
        avatarId: m['avatar_id'] as String?,
      );
}

/// Represents a check-in status
class CheckInStatus {
  final String userId;
  final String displayName;
  final DateTime checkInTime;
  final int order; // 1 = first (bottom of flame), 2 = second, etc.
  
  CheckInStatus({
    required this.userId,
    required this.displayName,
    required this.checkInTime,
    required this.order,
  });

  Map<String, dynamic> toSaved() => {
        'user_id': userId,
        'display_name': displayName,
        'check_in_time': checkInTime.toIso8601String(),
        'order': order,
      };

  factory CheckInStatus.fromSaved(Map<String, dynamic> m) => CheckInStatus(
        userId: m['user_id'] as String,
        displayName: m['display_name'] as String,
        checkInTime: DateTime.parse(m['check_in_time'] as String),
        order: m['order'] as int,
      );
}

/// Represents a team's streak data
class TeamStreak {
  final String id;
  final String teamId;
  final String teamName;
  final String teamEmoji;
  final int currentStreak;
  final int longestStreak;
  final int totalWorkouts;
  final int bestStreak;
  final DateTime? lastWorkoutDate;
  final DateTime? lastInteractionAt;  
  final bool isCoachMaxTeam;
  final List<TeamMember> members;
  final List<CheckInStatus> todayCheckIns;
  final bool isFavorite; 
  
  TeamStreak({
    required this.id,
    required this.teamId,
    required this.teamName,
    required this.teamEmoji,
    required this.currentStreak,
    required this.longestStreak,
    this.totalWorkouts = 0,
    this.bestStreak = 0,  
    required this.lastWorkoutDate,
    this.lastInteractionAt,        
    required this.isCoachMaxTeam,
    required this.members,
    required this.todayCheckIns,
    this.isFavorite = false, 
  });
  
  /// The saved copy's form (SavedCopy), read back by [fromSaved].
  Map<String, dynamic> toSaved() => {
        'id': id,
        'team_id': teamId,
        'team_name': teamName,
        'team_emoji': teamEmoji,
        'current_streak': currentStreak,
        'longest_streak': longestStreak,
        'total_workouts': totalWorkouts,
        'best_streak': bestStreak,
        'last_workout_date': lastWorkoutDate?.toIso8601String(),
        'last_interaction_at': lastInteractionAt?.toIso8601String(),
        'is_coach_max_team': isCoachMaxTeam,
        'members': [for (final m in members) m.toSaved()],
        'today_check_ins': [for (final c in todayCheckIns) c.toSaved()],
        'is_favorite': isFavorite,
      };

  factory TeamStreak.fromSaved(Map<String, dynamic> m) => TeamStreak(
        id: m['id'] as String,
        teamId: m['team_id'] as String,
        teamName: m['team_name'] as String,
        teamEmoji: m['team_emoji'] as String,
        currentStreak: m['current_streak'] as int,
        longestStreak: m['longest_streak'] as int,
        totalWorkouts: m['total_workouts'] as int,
        bestStreak: m['best_streak'] as int,
        lastWorkoutDate: m['last_workout_date'] == null
            ? null
            : DateTime.parse(m['last_workout_date'] as String),
        lastInteractionAt: m['last_interaction_at'] == null
            ? null
            : DateTime.parse(m['last_interaction_at'] as String),
        isCoachMaxTeam: m['is_coach_max_team'] as bool,
        members: [
          for (final x in m['members'] as List)
            TeamMember.fromSaved(Map<String, dynamic>.from(x as Map))
        ],
        todayCheckIns: [
          for (final x in m['today_check_ins'] as List)
            CheckInStatus.fromSaved(Map<String, dynamic>.from(x as Map))
        ],
        isFavorite: m['is_favorite'] as bool,
      );

  TeamStreak starred(bool on) => TeamStreak.fromSaved({...toSaved(), 'is_favorite': on});

  // ✅ PRESERVE ALL EXISTING HELPER METHODS
  
  /// Calculate completion percentage for today
  double get completionPercentage {
    if (members.isEmpty) return 0.0;
    final checkedInCount = todayCheckIns.length;
    return checkedInCount / members.length;
  }
  
  /// Check if all members have checked in today
  bool get isCompleteToday {
    return completionPercentage >= 1.0;
  }
  
  /// Check if streak is at risk (no one checked in yet)
  bool get isAtRisk {
    return todayCheckIns.isEmpty;
  }
}

// ============================================
// TEAM STREAK SERVICE
// ============================================

/// Shown when finish_checkin_session had nothing to credit (FIN-1).
const kNothingToFinishMessage = 'Nothing new to check in.';

/// Shown when a Finish is under 15 minutes (FIN-1 / complete_workout too_early).
const kTooEarlyToFinishMessage = 'Workouts count from 15 minutes.';

/// A plain sentence for a finish_checkin_session result that credited
/// nothing (FIN-1), else null.
String? finishNoopMessage(Map<String, dynamic> res) => switch (res['result']) {
      'nothing_to_finish' => kNothingToFinishMessage,
      'too_early' => kTooEarlyToFinishMessage,
      _ => null,
    };

/// A later solo session on a day already checked in: nothing new to credit
/// (the server's per-day unique key would make it a no-op, so it is not
/// asked), but the card still shows, with today's longest streak and no tick.
Map<String, dynamic> repeatCheckInResult(List<TeamStreak> streaks) => {
      'success': true,
      // No server call, so the session row is still there: the caller deletes it.
      'local_only': true,
      'teams_updated': 0,
      'partner_bonus_earned': false,
      'streak': streaks.isEmpty
          ? null
          : streaks.map((s) => s.currentStreak).reduce((a, b) => a > b ? a : b),
      'streak_before': null,
    };

/// The celebration flame's numbers from a finish_checkin_session result
/// [res]: the longest active streak (`streak`), and its count before this
/// check-in (`before`) from [before] (streak id to current_streak, read before
/// the credit). `before` is given only for a team the server says this
/// check-in updated, so a stale read never ticks for a change it did not make.
/// On a tie the updated team wins.
({int? streak, int? before}) longestStreak(
    Map<String, dynamic> res, Map<String, int>? before) {
  Map? best;
  for (final t in (res['teams'] as List? ?? const []).whereType<Map>()) {
    final n = t['new_streak'] as int?;
    if (n == null) continue;
    final top = best?['new_streak'] as int?;
    if (top == null ||
        n > top ||
        (n == top && t['updated'] == true && best!['updated'] != true)) {
      best = t;
    }
  }
  if (best == null) return (streak: null, before: null);
  return (
    streak: best['new_streak'] as int,
    before: best['updated'] == true ? (before?[best['streak_id']]) : null,
  );
}

/// The streak the check-in sheet shows: the highest current streak across
/// [streaks] (`now`), and what it becomes once this check-in lands (`atGoal`).
///
/// A team moves up only when the server's AND-gate would close the day
/// (`_recompute_team_streak`): I have not checked in today, every other human
/// member has a check-in or a break today, and the last complete day was
/// yesterday (or the streak is 0, which starts at 1). Anything else, including
/// a gap covered by break days, counts as no change, so the sheet never shows
/// a number the server will not give. [today] is my local `YYYY-MM-DD`.
({int now, int atGoal}) checkInStreakPreview(
  List<TeamStreak> streaks, {
  required String? myId,
  required Map<String, bool> onBreak,
  required bool checkedInToday,
  required String today,
}) {
  final t = DateTime.parse(today);
  final y = DateTime.utc(t.year, t.month, t.day - 1);
  var now = 0, atGoal = 0;
  for (final s in streaks) {
    final last = s.lastWorkoutDate;
    final consecutive = s.currentStreak == 0 ||
        (last != null &&
            last.year == y.year &&
            last.month == y.month &&
            last.day == y.day);
    final othersIn = s.members
        .where((m) => !m.isCoachMax && m.userId != myId)
        .every((m) =>
            onBreak[m.userId] == true ||
            s.todayCheckIns.any((c) => c.userId == m.userId));
    final advances = myId != null && !checkedInToday && consecutive && othersIn;
    final next = advances ? s.currentStreak + 1 : s.currentStreak;
    if (s.currentStreak > now) now = s.currentStreak;
    if (next > atGoal) atGoal = next;
  }
  return (now: now, atGoal: atGoal);
}

class TeamStreakService {
  final SupabaseClient _supabase;
  TeamStreakService({SupabaseClient? client}) : _supabase = client ?? Supabase.instance.client;
  late final BreakDayService _breakDayService = BreakDayService(client: _supabase);
  
  static const String coachMaxId = CoachMaxService.coachMaxId;

  // ============================================
  // GET ALL USER'S ACTIVE STREAKS
  // ============================================
  
  /// Get all active streaks for the current user.
  /// [strict] rethrows a failed read, and a team (or check-in) that fails to
  /// parse, instead of returning [] or a list without it, so a caller that
  /// saves the list can tell a failure from a real answer.
  Future<List<TeamStreak>> getAllUserStreaks({bool strict = false}) async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) {
        if (kDebugMode) debugLog('❌ No user logged in');
        return [];
      }


      // ✅ ONE round trip instead of 9+
      final response = await _supabase
          .rpc('get_user_streaks', params: {'p_user_id': currentUserId});

      if (response == null) return [];

      final List<dynamic> teamsData = response as List<dynamic>;
      final List<TeamStreak> streaks = [];

      for (final teamData in teamsData) {
        try {
          final teamId = teamData['team_id'] as String;
          final streakId = teamData['streak_id'] as String? ?? '';

          if (streakId.isEmpty) continue;

          // Parse members
          final membersRaw = teamData['members'] as List<dynamic>? ?? [];
          final members = membersRaw.map((m) => TeamMember(
            userId: m['user_id'] as String,
            displayName: m['display_name'] ?? 'Unknown',
            username: m['username'] as String?,
            isCoachMax: m['user_id'] == coachMaxId,
            avatarId: m['avatar_id'] as String?,
          )).toList();

          // Parse today's check-ins
          final checkInsRaw = teamData['today_check_ins'] as List<dynamic>? ?? [];
          int orderIndex = 0;
          final checkIns = <CheckInStatus>[];

          for (final c in checkInsRaw) {
            try {
              final checkInTime = DateTime.parse(c['checked_in_at'] as String);
              checkIns.add(CheckInStatus(
                userId: c['user_id'] as String,
                displayName: members.firstWhere(
                  (m) => m.userId == c['user_id'],
                  orElse: () => TeamMember(
                    userId: c['user_id'],
                    displayName: 'Unknown',
                    isCoachMax: false,
                  ),
                ).displayName,
                checkInTime: checkInTime,
                order: orderIndex + 1,
              ));
              orderIndex++;
            } catch (_) {
              if (strict) rethrow;
            }
          }

          // Sort check-ins by time
          checkIns.sort((a, b) => a.checkInTime.compareTo(b.checkInTime));
          for (int i = 0; i < checkIns.length; i++) {
            checkIns[i] = CheckInStatus(
              userId: checkIns[i].userId,
              displayName: checkIns[i].displayName,
              checkInTime: checkIns[i].checkInTime,
              order: i + 1,
            );
          }

          final streak = TeamStreak(
            id: streakId,
            teamId: teamId,
            teamName: teamData['team_name'] ?? 'Unnamed Team',
            teamEmoji: teamData['team_emoji'] ?? '🔥',
            currentStreak: teamData['current_streak'] ?? 0,
            longestStreak: teamData['best_streak'] ?? 0,
            totalWorkouts: teamData['total_workouts'] ?? 0,
            bestStreak: teamData['best_streak'] ?? 0,
            lastWorkoutDate: teamData['last_workout_date'] != null
                ? DateTime.parse(teamData['last_workout_date'])
                : null,
            lastInteractionAt: teamData['last_interaction_at'] != null
                ? DateTime.parse(teamData['last_interaction_at'])
                : null,
            isCoachMaxTeam: teamData['is_coach_max_team'] ?? false,
            members: members,
            todayCheckIns: checkIns,
            isFavorite: teamData['is_favorite'] ?? false,
          );

          streaks.add(streak);
          if (kDebugMode) debugLog('✅ Added streak: ${streak.teamName}');
        } catch (e) {
          if (kDebugMode) debugLog('❌ Error parsing team data: $e');
          if (strict) rethrow;
        }
      }

      // Sort: Coach Max first, then by highest streak
      streaks.sort((a, b) {
        if (a.isCoachMaxTeam && !b.isCoachMaxTeam) return -1;
        if (!a.isCoachMaxTeam && b.isCoachMaxTeam) return 1;
        return b.currentStreak.compareTo(a.currentStreak);
      });

      if (kDebugMode) {
        debugLog('✅ Returning ${streaks.length} active streaks');
        for (var s in streaks) {
          debugLog('  - ${s.teamName} (${s.teamId})');
        }
      }

      return streaks;
    } catch (e) {
      if (kDebugMode) debugLog('❌ Error getting user streaks: $e');
      if (strict) rethrow;
      return [];
    }
  }

  // ============================================
  // GET HIGHEST STREAK (for main display)
  // ============================================
  
  /// Get the user's highest current streak (for main dashboard display)
  Future<TeamStreak?> getHighestStreak() async {
    final streaks = await getAllUserStreaks();
    if (streaks.isEmpty) return null;
    
    // Return highest streak (already sorted)
    return streaks.reduce((a, b) => 
      a.currentStreak > b.currentStreak ? a : b
    );
  }

  // ============================================
  // CHECK-IN FOR ALL TEAMS
  // ============================================
  
  /// Check in for ALL active teams (one check-in updates all streaks)
  
  Future<Map<String, dynamic>> checkInAllTeams({
    String? selectedTemplateId,
    String? workoutName,
    String? workoutCategory,
    String? workoutEmoji,
    int? durationMinutes,
    String? notes,
    String? workoutId,
  }) async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) {
        return {'success': false, 'message': 'Not logged in'};
      }

      // The user's own local date key — matches safe_user_tz() server-side.
      final today = localTodayString();

      if (kDebugMode) debugLog('🔄 Check-in date: $today (user-local)');
      
      // Get all user's teams
      final streaks = await getAllUserStreaks();
      
      if (streaks.isEmpty) {
        return {'success': false, 'message': 'No teams found'};
      }

      // Check if already checked in today
      final alreadyCheckedIn = streaks.any((streak) => 
        streak.todayCheckIns.any((checkIn) => checkIn.userId == currentUserId)
      );
      
      if (alreadyCheckedIn) {
        return repeatCheckInResult(streaks);
      }

      // ✅ NEW: Log workout if template provided
      if (selectedTemplateId != null && workoutName != null && 
          workoutCategory != null && workoutEmoji != null && 
          durationMinutes != null) {
        
        final workoutHistoryService = WorkoutHistoryService();
        
        // Get buddy info from first non-Coach Max team
        String? buddyId;
        String? teamId;
        
        for (var streak in streaks) {
          if (!streak.isCoachMaxTeam && streak.members.length > 1) {
            teamId = streak.teamId;
            // Find the buddy (not current user)
            final buddy = streak.members.firstWhere(
              (m) => m.userId != currentUserId,
              orElse: () => streak.members.first,
            );
            buddyId = buddy.userId;
            break;
          }
        }
        
        await workoutHistoryService.logWorkout(
          templateId: selectedTemplateId,
          workoutName: workoutName,
          workoutCategory: workoutCategory,
          workoutEmoji: workoutEmoji,
          actualDurationMinutes: durationMinutes,
          buddyId: buddyId,
          teamId: teamId,
          notes: notes,
        );
        
        if (kDebugMode) debugLog('✅ Workout logged to history');
      }

      // Check-in, streak, rewards, break cancel and the Coach Max mirror all
      // run server-side in one call, credited to the local day the workout
      // STARTED (a Finish after midnight still counts for the start day).
      final res = Map<String, dynamic>.from(await _supabase.rpc(
        'finish_checkin_session',
        params: {'p_workout_id': workoutId},
      ) as Map);
      // The celebration flame: `streaks` above is the pre-credit read, so
      // the previous count needs no extra read.
      final flame = longestStreak(
          res, {for (final s in streaks) s.id: s.currentStreak});
      return {
        ...await applyFinishResult(res),
        'streak': flame.streak,
        'streak_before': flame.before,
      };
    } catch (e) {
      if (kDebugMode) debugLog('❌ Error checking in: $e');
      return {'success': false, 'message': 'Could not complete check-in. Please try again.'};
    }
  }

  /// Everything the client does after finish_checkin_session answers:
  /// achievements, milestone cosmetics, and the partner-bonus flag. Shared by
  /// the dashboard check-in and the Workout Schedule card's Finish.
  Future<Map<String, dynamic>> applyFinishResult(Map<String, dynamic> res) async {
    final noop = finishNoopMessage(res);
    if (noop != null) return {'success': false, 'noop': true, 'message': noop};
    // The credit is committed: show the new coins and xp now.
    unawaited(EconomySync.instance.refresh());
    markStale(AppTab.values.toSet()); // every tab shows part of a finished check-in
    final today = localTodayString();
      final creditDate = res['credit_date'] as String;
      final successCount = res['checked_in'] as int? ?? 0;
      if (successCount > 0) creditedDays.add(creditDate);

      for (final team in List<Map<String, dynamic>>.from(res['teams'] as List)) {
        if (team['updated'] == true) {
          await _afterStreakUpdate(
            streakId: team['streak_id'] as String,
            newStreak: team['new_streak'] as int,
            oldBestStreak: team['old_best_streak'] as int? ?? 0,
            newBestStreak: team['new_best_streak'] as int,
            day: creditDate,
          );
        }
      }
      if (res['did_level_up'] == true) {
        unawaited(AchievementService().checkLevelAchievements(res['new_level'] as int? ?? 1));
      }

      if (kDebugMode) {
        debugLog('✅ Checked in to $successCount team(s) for $creditDate');
      }

      // 🏆 Workout achievements are checked by the caller, after this
      // returns — they read the `workouts` table (status = 'completed'),
      // which for linked-workout flows is written by a concurrent
      // completeWorkoutWithDuration() call, so they can't safely run from
      // inside here without an ordering guarantee this function can't make.

      // Only decides whether the streak sheet shows: a failed read must not turn
      // a credited check-in into a failed one.
      var partnerBonus = false;
      try {
        partnerBonus = await _supabase
                .from('coin_transactions')
                .select('id')
                .eq('user_id', _supabase.auth.currentUser!.id)
                .eq('transaction_type', 'partner_bonus')
                .gte('created_at', '${today}T00:00:00Z')
                .maybeSingle() !=
            null;
      } catch (e) {
        debugLog('⚠️ Could not read the partner bonus: $e');
      }

      return {
        'success': true,
        'message': 'Checked in to $successCount team${successCount == 1 ? '' : 's'}!',
        'teams_updated': successCount,
        'break_cancelled': res['break_cancelled'] == true,
        'partner_bonus_earned': partnerBonus,
      };
  }

  /// Client-side follow-ups once the server has advanced a streak:
  /// achievement checks (fire-and-forget) and milestone cosmetics.
  Future<void> _afterStreakUpdate({
    required String streakId,
    required int newStreak,
    required int oldBestStreak,
    required int newBestStreak,
    required String day,
  }) async {
    try {
      // Recomputed only to gate the co-op achievement check below — NOT
      // used for any reward payout (those are server-side now).
      final coopCheckIns = await _supabase
          .from('daily_team_checkins')
          .select('user_id')
          .eq('team_streak_id', streakId)
          .eq('check_in_date', day)
          .neq('user_id', coachMaxId);
      final partnerAlsoCheckedIn = coopCheckIns.length >= 2;

      // 🏆 Achievement checks — fire-and-forget
      unawaited(() async {
        final achievementService = AchievementService();

        await achievementService.checkStreakAchievements(
          currentStreak: newStreak,
          bestStreak: newBestStreak,
          previousBest: oldBestStreak,
          isRealBuddy: true, // unchanged: the old caller never passed isCoachMaxTeam
          teamStreakId: streakId,
        );

        await achievementService.checkCoinAchievements();

        if (partnerAlsoCheckedIn) {
          final checkins = await _supabase
              .from('daily_team_checkins')
              .select('user_id, check_in_time')
              .eq('team_streak_id', streakId)
              .eq('check_in_date', day);

          if (checkins.length >= 2) {
            final times = checkins
                .map((c) => DateTime.parse(c['check_in_time'] as String))
                .toList()
              ..sort();
            await achievementService.checkCoopAchievements(
              teamStreakId: streakId,
              myCheckInTime: times.last,
              partnerCheckInTime: times.first,
            );
          }
        }
      }());
    } catch (e) {
      if (kDebugMode) debugLog('❌ Error after streak update: $e');
    }
  }

  // ============================================
  // CHECK IF USER HAS CHECKED IN TODAY
  // ============================================
  
  /// Check if user has checked in to ANY team today
  /// [strict] rethrows a failed read instead of returning false, so the
  /// dashboard refresh can tell a failure from a real answer.
  Future<bool> hasCheckedInToday({bool strict = false}) async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) return false;

      // The user's own local date key — matches safe_user_tz() server-side.
      final today = localTodayString();

      final response = await _supabase
          .from('daily_team_checkins')
          .select('id')
          .eq('user_id', currentUserId)
          .eq('check_in_date', today)
          .limit(1);

      return response.isNotEmpty;
    } catch (e) {
      if (kDebugMode) debugLog('❌ Error checking today status: $e');
      if (strict) rethrow;
      return false;
    }
  }

  Future<void> checkAndResetBrokenStreaks() async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) return;

      if (kDebugMode) debugLog('🔍 Checking for broken streaks...');

      final streaks = await getAllUserStreaks();
      
      for (final streak in streaks) {
        await _checkStreakStatus(streak);
      }

      if (kDebugMode) debugLog('✅ Streak check complete');
    } catch (e) {
      if (kDebugMode) debugLog('❌ Error checking streaks: $e');
    }
  }

  /// Check if a specific streak should be reset
  Future<void> _checkStreakStatus(TeamStreak streak) async {
    try {
      if (streak.lastWorkoutDate == null) return;
      if (streak.currentStreak == 0) return; // Already reset, nothing to do

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final lastWorkout = DateTime(
        streak.lastWorkoutDate!.year,
        streak.lastWorkoutDate!.month,
        streak.lastWorkoutDate!.day,
      );

      // ✅ If last workout was today or yesterday, streak is fine
      if (lastWorkout.isAtSameMomentAs(today) ||
          lastWorkout.isAtSameMomentAs(yesterday)) {
        return;
      }

      // ✅ NEW: If ANY member has checked in today, don't reset
      // The streak just hasn't been incremented yet (waiting for partner)
      final anyCheckedInToday = streak.todayCheckIns.isNotEmpty;
      if (anyCheckedInToday) {
        if (kDebugMode) debugLog('⏳ ${streak.teamName}: partial check-in today, skipping reset');
        return;
      }

      // Check if gap is filled with break days
      final daysSinceLastWorkout = today.difference(lastWorkout).inDays;

      final membersResponse = await _supabase
          .from('team_members')
          .select('user_id')
          .eq('team_id', streak.teamId)
          .neq('user_id', coachMaxId);

      final memberIds = membersResponse.map((m) => m['user_id'] as String).toList();

      bool gapIsValid = true;

      for (int i = 1; i < daysSinceLastWorkout; i++) {
        final checkDate = lastWorkout.add(Duration(days: i));
        final checkDateStr = DateTime(checkDate.year, checkDate.month, checkDate.day)
            .toIso8601String()
            .split('T')[0];

        final breakStatus = await _breakDayService.getTeamBreakDayStatus(memberIds, checkDateStr);
        final everyoneOnBreak = memberIds.every((userId) => breakStatus[userId] ?? false);

        if (!everyoneOnBreak) {
          gapIsValid = false;
          break;
        }
      }

      if (!gapIsValid) {
        // LIVE-15 fix: this used to call a client-side _resetStreak() that
        // wrote current_streak=0 directly -- one of the two direct writes
        // that made team_streaks.current_streak client-trustable in the
        // first place. reconcile_stale_streaks() already does this same
        // reset, more correctly (per-member timezone-aware gap detection,
        // STRICT one-miss-breaks-it, vs. this function's single shared
        // "today" and simple break-day scan), via pg_cron
        // ("reconcile-stale-streaks-hourly", every hour at :05). No return
        // value or UI state depended on the old call (fire-and-forget from
        // checkAndResetBrokenStreaks, Future<void> throughout) -- nothing
        // to replace it with here.
        if (kDebugMode) debugLog('💔 Broken streak detected, cron will reset: ${streak.teamName}');
      } else {
        if (kDebugMode) debugLog('✅ Gap filled by break days: ${streak.teamName}');
      }
    } catch (e) {
      if (kDebugMode) debugLog('❌ Error checking streak status: $e');
    }
  }

  /// My own star on a streak; nobody else sees it. A star that is already
  /// there counts as saved. Throws when it fails.
  Future<void> setStar(String teamId, {required bool on}) async {
    final star = {'team_id': teamId, 'user_id': _supabase.auth.currentUser!.id};
    final stars = _supabase.from('buddy_stars');
    if (on) {
      // No UPDATE grant on this table, so never a merging upsert.
      await stars.upsert(star, onConflict: 'team_id,user_id', ignoreDuplicates: true);
    } else {
      await stars.delete().match(star);
    }
  }
}
