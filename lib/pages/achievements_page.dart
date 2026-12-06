// lib/pages/achievements_page.dart
import 'dart:async';

import 'package:flutter/material.dart';
import '../services/achievement_service.dart';
import '../services/level_service.dart';
import '../services/saved_copy.dart';
import '../services/tab_refresh.dart' show profileZone;
import '../utils/crash_report.dart';
import '../theme/achievement_icons.dart';
import '../theme/app_theme.dart';
import '../theme/keeper_colors.dart';
import '../theme/accent_theme_provider.dart';
import '../widgets/coin_glyph.dart';
import '../widgets/skeleton_box.dart';
import 'package:provider/provider.dart';
import '../utils/run_once.dart';

/// What the Achievements page knows, part by part. A null part was never
/// answered by the server or the saved copy, and is never painted as a default.
typedef AchievementParts = ({List<Achievement>? all, LevelInfo? level});

const AchievementParts noAchievementParts = (all: null, level: null);

/// What the page knows after a load: each part the server answered, else the
/// one known now (the saved copy or an earlier load). A null in [answered] is
/// a failed read, so a failing part never blocks the other.
@visibleForTesting
AchievementParts achievementsAfterLoad(AchievementParts shown, AchievementParts answered) => (
      all: answered.all ?? shown.all,
      level: answered.level ?? shown.level,
    );

/// Whether both parts are known. Until then the page stays on the skeleton, so
/// no default is painted. Also the rule for saving: only a load whose own
/// answers are both in is written, so the saved copy never holds a default or
/// a partial list.
@visibleForTesting
bool achievementsReady(AchievementParts p) => p.all != null && p.level != null;

/// What one load saves, or null unless both of its own reads answered: a
/// failed read, a default or a partial list is never written.
@visibleForTesting
Map<String, dynamic>? achievementsSavedPayload(AchievementParts answered) =>
    achievementsReady(answered)
        ? {
            'all': [for (final a in answered.all!) a.toSaved()],
            'level': answered.level!.toSaved(),
          }
        : null;

/// Reads [achievementsSavedPayload]'s output back. No achievements, or a part
/// of the wrong shape, throws (corrupt).
@visibleForTesting
AchievementParts achievementsFromSaved(Object d) {
  final m = d as Map<String, dynamic>;
  final all = [
    for (final a in m['all'] as List) Achievement.fromSaved(Map<String, dynamic>.from(a as Map)),
  ];
  if (all.isEmpty) throw const FormatException('no achievements saved');
  return (all: all, level: LevelInfo.fromSaved(Map<String, dynamic>.from(m['level'] as Map)));
}

class AchievementsPage extends StatefulWidget {
  const AchievementsPage({super.key});

  @override
  State<AchievementsPage> createState() => _AchievementsPageState();
}

class _AchievementsPageState extends State<AchievementsPage>
    with SingleTickerProviderStateMixin {
  final AchievementService _achievementService = AchievementService();
  final LevelService _levelService = LevelService();

  AchievementParts _parts = noAchievementParts;
  // The page builds only once [achievementsReady], so the fallback is never painted.
  List<Achievement> get _all => _parts.all ?? const [];
  LevelInfo? get _levelInfo => _parts.level;
  bool _isLoading = true;
  final _once = RunOnce();

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  static final _categoryMeta = {
    for (final (k, label) in const [
      ('streak', 'Streak'),
      ('workout', 'Workout'),
      ('coop', 'Co-op'),
      ('social', 'Social'),
      ('milestone', 'Milestone'),
      ('prestige', 'Prestige'),
      ('loyalty', 'Loyalty'),
      ('fun', 'Fun'),
      ('avatar_unlock', 'Avatars'),
    ])
      k: (achievementCategoryIcon(k), label),
  };

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _restoreSaved();
    _load();
  }

  @override
  void dispose() {
    _once.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  /// First paint from the saved copy. A load that already answered both parts
  /// wins; one that answered only some leaves the rest to the saved copy.
  Future<void> _restoreSaved() async {
    final saved = await SavedCopy.read<AchievementParts>(
      SavedCopy.uid,
      'achievements',
      maxAge: kSavedMaxAgeAchievements,
      parse: achievementsFromSaved,
    );
    if (saved == null || !mounted || achievementsReady(_parts)) return;
    setState(() {
      _parts = achievementsAfterLoad(saved, _parts);
      _isLoading = false;
    });
    _fadeController.forward(from: 0);
  }

  void _retry() {
    setState(() => _isLoading = true);
    _load();
  }

  Future<void> _load() async {
    // Each read answers null when it fails: one failing part never blocks the
    // other, and no error is left unobserved. Offline is expected; anything
    // else is sent to Crashlytics as a non-fatal.
    Future<T?> part<T>(String label, Future<T> read) =>
        read.then<T?>((v) => v, onError: (Object e, StackTrace st) {
          reportNonFatal(e, st, label);
          return null;
        });

    try {
      final (all, level) = await (
        part('achievements_list', _achievementService.getAll(strict: true)),
        part('achievements_level', _levelService.getLevelInfo()),
      ).wait;
      if (!mounted) return;

      // A real account always has a catalogue, so an empty list is a failed read too.
      final answered = (all: all == null || all.isEmpty ? null : all, level: level);
      final wasReady = achievementsReady(_parts);
      setState(() {
        _parts = achievementsAfterLoad(_parts, answered);
        _isLoading = false;
      });

      final payload = achievementsSavedPayload(answered);
      if (payload != null) {
        unawaited(SavedCopy.write(SavedCopy.uid, 'achievements', payload, zone: profileZone));
      }
      // Only when the page just appeared: a refresh over shown data must not blink it.
      if (!wasReady) _fadeController.forward(from: 0);
    } catch (e, st) {
      reportNonFatal(e, st, 'achievements_load');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Buckets ────────────────────────────────────────────────
  List<Achievement> get _inProgress =>
      _all.where((a) => !a.isUnlocked && a.hasProgress).toList()
        ..sort((a, b) => b.progressPercent.compareTo(a.progressPercent));

  List<Achievement> get _locked =>
      _all.where((a) => !a.isUnlocked && !a.hasProgress).toList();

  List<Achievement> get _completed =>
      _all.where((a) => a.isUnlocked).toList()
        ..sort((a, b) => (b.unlockedAt ?? DateTime(0))
            .compareTo(a.unlockedAt ?? DateTime(0)));

  int get _totalUnlocked => _completed.length;
  int get _totalXpEarned =>
      _completed.fold(0, (s, a) => s + a.xpReward);
  int get _totalCoinsEarned =>
      _completed.fold(0, (s, a) => s + a.coinReward);
  double get _overallPct =>
      _all.isEmpty ? 0.0 : _totalUnlocked / _all.length;

  // ── Colours ────────────────────────────────────────────────
  Color _rarityColor(String rarity) {
    // Called only during build (via _buildRow), so watch is safe here.
    final accentPalette = context.watch<AccentThemeProvider>().palette;
    final appColors = AppColors.of(context);
    switch (rarity) {
      case 'uncommon':  return accentPalette.statusInfo.withValues(alpha: 0.55);
      case 'rare':      return accentPalette.statusInfo.withValues(alpha: 0.75);
      case 'epic':      return accentPalette.statusInfo;
      case 'legendary': return appColors.warn;
      default:          return appColors.subtleText;
    }
  }

  /// Rarity pill fill. The tier ramp now lives in the contrast floor rather
  /// than a flat alpha: `withOpacity(0.13)` *overwrote* _rarityColor's
  /// 0.55/0.75/1.0 ramp, so every tier rendered identically — and at ~1.2:1,
  /// invisibly. tint() computes whatever alpha each floor needs on the
  /// current accent, so higher tiers stay visibly bolder.
  Color _rarityBg(String rarity) => AppColors.of(context).tint(
        // opaque hue — the tier ramp is re-expressed as the floor below
        _rarityColor(rarity).withValues(alpha: 1),
        floor: _rarityFloor(rarity),
      );

  /// Mirrors the old 0.55 / 0.75 / 1.0 intent: rarer reads bolder.
  /// Epic and legendary tie, as they did before (both were full-strength).
  double _rarityFloor(String rarity) {
    switch (rarity) {
      case 'rare':      return 1.8;
      case 'epic':      return 2.1;
      case 'legendary': return 2.1;
      default:          return 1.5; // common, uncommon
    }
  }

  Color _categoryAccent(String category) =>
      achievementCategoryColors[category] ?? achievementCategoryDefault;

  Map<String, int> get _categoryUnlockCounts {
    final counts = <String, int>{};
    for (final a in _completed) {
      counts[a.category] = (counts[a.category] ?? 0) + 1;
    }
    return counts;
  }

  // ══════════════════════════════════════════════════════════════
  // TAP SHEETS
  // ══════════════════════════════════════════════════════════════

  Future<void> _showOverallSheet(BuildContext context) {
    final appColors = AppColors.of(context);
    final accentPalette = context.read<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final pct = _overallPct;
    final remaining = _all.length - _totalUnlocked;
    final inProgressCount = _inProgress.length;
    final lockedCount = _locked.length;

    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _Sheet(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SheetHeader(
              iconWidget: Icon(Icons.bar_chart_rounded,
                  size: 26, color: accentPalette.statusInfo),
              title: 'Overall progress',
              subtitle: '$_totalUnlocked of ${_all.length} achievements',
              appColors: appColors,
              cs: cs,
            ),
            const SizedBox(height: 20),
            // Big progress ring (linear here, clean)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 10,
                backgroundColor: appColors.divider,
                valueColor: AlwaysStoppedAnimation(accentPalette.statusInfo),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('0', style: TextStyle(fontSize: 10, color: appColors.subtleText)),
                Text('${(pct * 100).round()}% complete',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface)),
                Text('${_all.length}',
                    style: TextStyle(fontSize: 10, color: appColors.subtleText)),
              ],
            ),
            const SizedBox(height: 24),
            // Breakdown rows
            _SheetStatRow(label: 'Completed', value: '$_totalUnlocked',
                color: accentPalette.statusSuccess, appColors: appColors, cs: cs),
            const SizedBox(height: 10),
            _SheetStatRow(label: 'In progress', value: '$inProgressCount',
                color: accentPalette.action, appColors: appColors, cs: cs),
            const SizedBox(height: 10),
            _SheetStatRow(label: 'Locked', value: '$lockedCount',
                color: appColors.subtleText, appColors: appColors, cs: cs),
            const SizedBox(height: 10),
            _SheetStatRow(label: 'Still to unlock', value: '$remaining',
                color: accentPalette.statusInfo, appColors: appColors, cs: cs),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showStreakSheet(BuildContext context) {
    final appColors = AppColors.of(context);
    final accentPalette = context.read<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final streakAchs = _all
        .where((a) => a.category == 'streak')
        .toList()
      ..sort((a, b) => a.targetValue.compareTo(b.targetValue));
    final bestCompleted = _completed
        .where((a) => a.category == 'streak')
        .toList()
      ..sort((a, b) => b.targetValue.compareTo(a.targetValue));
    final bestDays =
        bestCompleted.isNotEmpty ? bestCompleted.first.targetValue : 0;

    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _Sheet(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SheetHeader(
              iconWidget: Icon(achievementCategoryIcon('streak'),
                  size: 26, color: accentPalette.action),
              title: 'Streak milestones',
              subtitle: 'Best: $bestDays days in a row',
              appColors: appColors,
              cs: cs,
            ),
            const SizedBox(height: 16),
            Text('Streak achievements',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: appColors.subtleText,
                    letterSpacing: 0.5)),
            const SizedBox(height: 10),
            ...streakAchs.map((a) {
              final done = a.isUnlocked;
              final inProg = !done && a.hasProgress;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: done
                            ? accentPalette.action.withValues(alpha: 0.15)
                            : appColors.sectionBackground,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        done ? Icons.check : Icons.lock_outline,
                        size: 13,
                        color: done
                            ? accentPalette.action
                            : appColors.subtleText,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.name,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: done
                                      ? cs.onSurface
                                      : appColors.subtleText)),
                          if (inProg) ...[
                            const SizedBox(height: 3),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: a.progressPercent,
                                minHeight: 3,
                                backgroundColor: appColors.divider,
                                valueColor: AlwaysStoppedAnimation(
                                    accentPalette.action),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${a.targetValue}d',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: done
                              ? accentPalette.action
                              : appColors.subtleText),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Future<void> _showXpSheet(BuildContext context) {
    final appColors = AppColors.of(context);
    final accentPalette = context.read<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final li = _levelInfo;

    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _Sheet(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SheetHeader(
              iconWidget: Icon(Icons.bolt_rounded,
                  size: 26, color: accentPalette.statusInfo),
              title: 'XP & level',
              subtitle: li != null ? li.title : 'Keep going!',
              appColors: appColors,
              cs: cs,
            ),
            const SizedBox(height: 20),
            if (li != null) ...[
              // Level progress bar
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: accentPalette.statusInfo,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text('Lv ${li.level}',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.of(context).readableForeground(accentPalette.statusInfo))),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: li.progressPercent,
                        minHeight: 8,
                        backgroundColor: appColors.divider,
                        valueColor: AlwaysStoppedAnimation(
                            accentPalette.statusInfo),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: appColors.sectionBackground,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: appColors.cardBorder, width: 0.5),
                    ),
                    child: Text('Lv ${li.level + 1}',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: appColors.subtleText)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  '${li.xpIntoCurrentLevel} / ${li.xpForNextLevel - li.xpForThisLevel} XP  ·  ${li.xpNeededForNext} to next level',
                  style: TextStyle(
                      fontSize: 11, color: appColors.subtleText),
                ),
              ),
              const SizedBox(height: 24),
            ],
            Text('How to earn XP',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: appColors.subtleText,
                    letterSpacing: 0.5)),
            const SizedBox(height: 10),
            _SheetStatRow(
                label: 'Daily check-in',
                value: '+20 XP',
                color: accentPalette.statusSuccess,
                appColors: appColors,
                cs: cs),
            const SizedBox(height: 8),
            _SheetStatRow(
                label: 'Partner also checked in',
                value: '+10 XP',
                color: accentPalette.statusSuccess,
                appColors: appColors,
                cs: cs),
            const SizedBox(height: 8),
            _SheetStatRow(
                label: '7-day streak milestone',
                value: '+50 XP',
                color: accentPalette.action,
                appColors: appColors,
                cs: cs),
            const SizedBox(height: 8),
            _SheetStatRow(
                label: '30-day streak milestone',
                value: '+50 XP',
                color: accentPalette.action,
                appColors: appColors,
                cs: cs),
            const SizedBox(height: 8),
            _SheetStatRow(
                label: 'Achievement unlocked',
                value: 'varies',
                color: accentPalette.statusInfo,
                appColors: appColors,
                cs: cs),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showCoinsSheet(BuildContext context) {
    final appColors = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final topEarners = [..._completed]
      ..sort((a, b) => b.coinReward.compareTo(a.coinReward));
    final top5 = topEarners.take(5).toList();

    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _Sheet(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SheetHeader(
              iconWidget: CoinGlyph(size: 26),
              title: 'Coins',
              subtitle: '$_totalCoinsEarned earned from achievements',
              appColors: appColors,
              cs: cs,
            ),
            const SizedBox(height: 20),
            _SheetMiniCard(
              label: 'Earned from achievements',
              value: '$_totalCoinsEarned',
              color: appColors.warn,
              appColors: appColors,
              cs: cs,
            ),
            if (top5.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Top coin earners you\'ve unlocked',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: appColors.subtleText,
                      letterSpacing: 0.5)),
              const SizedBox(height: 10),
              ...top5.map((a) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Icon(achievementCategoryIcon(a.category),
                            size: 20, color: _categoryAccent(a.category)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(a.name,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface)),
                        ),
                        Text.rich(
                          TextSpan(
                            text: '+${a.coinReward} ',
                            children: [
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: CoinGlyph(size: 13),
                              ),
                            ],
                          ),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: appColors.warn),
                        ),
                      ],
                    ),
                  )),
            ] else ...[
              const SizedBox(height: 20),
              Center(
                child: Text('Unlock achievements to earn coins!',
                    style: TextStyle(
                        fontSize: 13, color: appColors.subtleText)),
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // MAIN BUILD
  // ══════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final accentPalette = context.watch<AccentThemeProvider>().palette;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: _isLoading
            ? _buildSkeleton(context)
            // Nothing known yet and the load failed: the skeleton with a retry, never defaults.
            : !achievementsReady(_parts)
            ? _buildSkeleton(context, failed: true)
            : FadeTransition(
                opacity: _fadeAnimation,
                child: RefreshIndicator(
                  onRefresh: _load,
                  color: Theme.of(context).colorScheme.primary,
                  child: CustomScrollView(
                    slivers: [
                      _buildHeroHeader(context),
                      _buildBentoGrid(context),
                      if (_inProgress.isNotEmpty) ...[
                        _buildSectionHeader(context,
                            label: 'In progress',
                            count: _inProgress.length,
                            color: accentPalette.action),
                        _buildList(_inProgress, context,
                            showProgress: true, dimmed: false),
                      ],
                      if (_locked.isNotEmpty) ...[
                        _buildSectionHeader(context,
                            label: 'Locked',
                            count: _locked.length,
                            color: AppColors.of(context).subtleText),
                        _buildList(_locked, context,
                            showProgress: false, dimmed: true),
                      ],
                      if (_completed.isNotEmpty) ...[
                        _buildSectionHeader(context,
                            label: 'Completed',
                            count: _completed.length,
                            color: accentPalette.statusSuccess),
                        _buildList(_completed, context,
                            showProgress: false,
                            dimmed: false,
                            showRewards: true,
                            ranked: true),
                      ],
                      const SliverToBoxAdapter(
                          child: SizedBox(height: 40)),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // HERO HEADER
  // ══════════════════════════════════════════════════════════════
  Widget _buildHeroHeader(BuildContext context) {
    final appColors = AppColors.of(context);
    final accentPalette = context.watch<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final level = _levelInfo!.level;
    final pctDisplay = '${(_overallPct * 100).round()}%';

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: appColors.cardBackground,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: appColors.cardBorder, width: 0.5),
                    ),
                    child: Icon(Icons.arrow_back_ios_new,
                        size: 14, color: cs.onSurface),
                  ),
                ),
                const SizedBox(width: 10),
                Text('GYM BUDDY',
                    style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: accentPalette.action)),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                      height: 0.5,
                      color: accentPalette.action.withValues(alpha: 0.25)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RichText(
              text: TextSpan(
                style: TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -2,
                  height: 0.88,
                  color: cs.onSurface,
                ),
                children: [
                  const TextSpan(text: 'ACHIEVE\n'),
                  TextSpan(
                    text: 'MENTS',
                    style: TextStyle(
                        color: isDark
                            ? accentPalette.statusInfo
                            : appColors.secondaryAccent),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                // Level badge — tappable, opens XP sheet
                GestureDetector(
                  onTap: () => _once.run(() => _showXpSheet(context)),
                  child: _heroBadge('Lv $level',
                      bg: accentPalette.statusInfo, fg: AppColors.of(context).readableForeground(accentPalette.statusInfo)),
                ),
                const SizedBox(width: 8),
                Expanded(
                    child: Container(
                        height: 0.5, color: appColors.divider)),
                const SizedBox(width: 8),
                _heroBadge('$pctDisplay complete',
                    bg: accentPalette.action.withValues(alpha: 0.14),
                    fg: accentPalette.action,
                    border: accentPalette.action.withValues(alpha: 0.3)),
              ],
            ),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }

  Widget _heroBadge(String label,
      {required Color bg, required Color fg, Color? border}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border:
            border != null ? Border.all(color: border, width: 0.5) : null,
      ),
      child: Text(label.toUpperCase(),
          style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: fg)),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // BENTO GRID
  // ══════════════════════════════════════════════════════════════
  Widget _buildBentoGrid(BuildContext context) {
    final accentPalette = context.watch<AccentThemeProvider>().palette;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _bentoProgress(context)),
                const SizedBox(width: 6),
                Expanded(child: _bentoStreak(context)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                    child: _bentoStat(context,
                        iconWidget: Icon(Icons.bolt_rounded,
                            size: 16, color: accentPalette.statusSuccess),
                        value: _totalXpEarned.toString(),
                        label: 'XP Earned',
                        color: accentPalette.statusSuccess,
                        onTap: () => _once.run(() => _showXpSheet(context)))),
                const SizedBox(width: 6),
                Expanded(
                    child: _bentoStat(context,
                        iconWidget: CoinGlyph(size: 16),
                        value: _totalCoinsEarned.toString(),
                        label: 'Coins',
                        color: AppColors.of(context).warn,
                        onTap: () => _once.run(() => _showCoinsSheet(context)))),
              ],
            ),
            const SizedBox(height: 6),
            _bentoCategoryTile(context),
          ],
        ),
      ),
    );
  }

  Widget _bentoTile(BuildContext context, Widget child,
      {VoidCallback? onTap}) {
    final appColors = AppColors.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: appColors.cardBackground,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: appColors.cardBorder, width: 0.5),
        ),
        child: child,
      ),
    );
  }

  Widget _bentoProgress(BuildContext context) {
    final appColors = AppColors.of(context);
    final accentPalette = context.watch<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final pct = _overallPct;
    return _bentoTile(
      context,
      onTap: () => _once.run(() => _showOverallSheet(context)),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('OVERALL',
                    style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: appColors.subtleText)),
                const Spacer(),
                Icon(Icons.chevron_right,
                    size: 14, color: appColors.subtleText),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${(pct * 100).round()}',
                    style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.5,
                        height: 1,
                        color: cs.onSurface)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('%',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: appColors.subtleText)),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text('$_totalUnlocked of ${_all.length} unlocked',
                style:
                    TextStyle(fontSize: 9, color: appColors.subtleText)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 3,
                backgroundColor: appColors.divider,
                valueColor: AlwaysStoppedAnimation(
                    accentPalette.statusInfo),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bentoStreak(BuildContext context) {
    final appColors = AppColors.of(context);
    final accentPalette = context.watch<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;
    final streakAch = _completed
        .where((a) => a.category == 'streak')
        .toList()
      ..sort((a, b) => b.targetValue.compareTo(a.targetValue));
    final bestDays =
        streakAch.isNotEmpty ? streakAch.first.targetValue : 0;
    final dotsOn = bestDays > 0
        ? (bestDays >= 30 ? 7 : (bestDays ~/ 5).clamp(1, 7))
        : 0;

    return _bentoTile(
      context,
      onTap: () => _once.run(() => _showStreakSheet(context)),
      Stack(
        children: [
          Positioned(
            right: 2,
            bottom: 2,
            child: Icon(Icons.local_fire_department_rounded,
                size: 48, color: cs.onSurface.withValues(alpha: 0.06)),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('BEST STREAK',
                        style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: accentPalette.action)),
                    const Spacer(),
                    Icon(Icons.chevron_right,
                        size: 14, color: appColors.subtleText),
                  ],
                ),
                const SizedBox(height: 6),
                Text('$bestDays',
                    style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.5,
                        height: 1,
                        color: cs.onSurface)),
                const SizedBox(height: 3),
                Text('days in a row',
                    style: TextStyle(
                        fontSize: 9, color: appColors.subtleText)),
                const SizedBox(height: 8),
                Row(
                  children: List.generate(7, (i) {
                    return Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 3),
                      decoration: BoxDecoration(
                        color: i < dotsOn
                            ? accentPalette.action
                            : appColors.divider,
                        shape: BoxShape.circle,
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bentoStat(BuildContext context,
      {required Widget iconWidget,
      required String value,
      required String label,
      required Color color,
      VoidCallback? onTap}) {
    final appColors = AppColors.of(context);
    return _bentoTile(
      context,
      onTap: onTap,
      Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                iconWidget,
                const Spacer(),
                if (onTap != null)
                  Icon(Icons.chevron_right,
                      size: 14, color: appColors.subtleText),
              ],
            ),
            const SizedBox(height: 6),
            Text(value,
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.8,
                    height: 1,
                    color: color)),
            const SizedBox(height: 3),
            Text(label.toUpperCase(),
                style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: appColors.subtleText)),
          ],
        ),
      ),
    );
  }

  Widget _bentoCategoryTile(BuildContext context) {
    final appColors = AppColors.of(context);
    final counts = _categoryUnlockCounts;
    return _bentoTile(
      context,
      Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('BY CATEGORY',
                    style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: appColors.subtleText)),
                const SizedBox(width: 8),
                Expanded(
                    child: Container(
                        height: 0.5, color: appColors.divider)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: _categoryMeta.entries.map((e) {
                final cat = e.key;
                final catIcon = e.value.$1;
                final shortName = e.value.$2;
                final n = counts[cat] ?? 0;
                final accent = _categoryAccent(cat);
                return Expanded(
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            vertical: 5, horizontal: 2),
                        decoration: BoxDecoration(
                          color: appColors.sectionBackground,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                              color: appColors.cardBorder, width: 0.5),
                        ),
                        child: Column(
                          children: [
                            Icon(catIcon,
                                size: 14,
                                color: n > 0
                                    ? accent
                                    : appColors.subtleText),
                            const SizedBox(height: 2),
                            Text('$n',
                                style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: n > 0
                                        ? accent
                                        : appColors.subtleText)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(shortName,
                          style: TextStyle(
                              fontSize: 7, color: appColors.subtleText),
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // SECTION HEADER
  // ══════════════════════════════════════════════════════════════
  Widget _buildSectionHeader(BuildContext context,
      {required String label,
      required int count,
      required Color color}) {
    final appColors = AppColors.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(
          children: [
            Expanded(
                child:
                    Container(height: 0.5, color: appColors.divider)),
            const SizedBox(width: 10),
            Text(label.toUpperCase(),
                style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: color)),
            const SizedBox(width: 8),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: appColors.sectionBackground,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text('$count',
                  style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: appColors.subtleText)),
            ),
            const SizedBox(width: 10),
            Expanded(
                child:
                    Container(height: 0.5, color: appColors.divider)),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // ACHIEVEMENT LIST
  // ══════════════════════════════════════════════════════════════
  Widget _buildList(List<Achievement> items, BuildContext context,
      {required bool showProgress,
      required bool dimmed,
      bool showRewards = false,
      bool ranked = false}) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (ctx, i) => _buildRow(ctx, items[i],
              showProgress: showProgress,
              dimmed: dimmed,
              showRewards: showRewards,
              rank: ranked ? i + 1 : null),
          childCount: items.length,
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, Achievement a,
      {required bool showProgress,
      required bool dimmed,
      required bool showRewards,
      int? rank}) {
    final appColors = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final accent = _categoryAccent(a.category);
    final rColor = _rarityColor(a.rarity);
    final rBg = _rarityBg(a.rarity);

    return Opacity(
      opacity: dimmed ? 0.4 : 1.0,
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        decoration: BoxDecoration(
          color: appColors.cardBackground,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: appColors.cardBorder, width: 0.5),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9.5),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 3,
                  color: dimmed ? Colors.transparent : accent,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 9, 9, 9),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 16,
                          child: Text(
                            rank != null ? '$rank' : '—',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: appColors.subtleText),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Icon(
                            dimmed
                                ? Icons.lock_rounded
                                : achievementCategoryIcon(a.category),
                            size: 20,
                            color: dimmed ? appColors.subtleText : accent),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(a.name,
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: dimmed
                                          ? appColors.subtleText
                                          : cs.onSurface)),
                              const SizedBox(height: 1),
                              Text(a.description,
                                  style: TextStyle(
                                      fontSize: 9,
                                      color: appColors.subtleText),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              if (showProgress) ...[
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(2),
                                        child: LinearProgressIndicator(
                                          value: a.progressPercent,
                                          minHeight: 3,
                                          backgroundColor: appColors.divider,
                                          valueColor:
                                              AlwaysStoppedAnimation(accent),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                        '${(a.progressPercent * 100).round()}%',
                                        style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w700,
                                            color: accent)),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text('${a.progress ?? 0} / ${a.targetValue}',
                                    style: TextStyle(
                                        fontSize: 8,
                                        color: appColors.subtleText)),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (showRewards) ...[
                              Text('+${a.xpReward} XP',
                                  style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: rColor)),
                              Text.rich(
                                TextSpan(
                                  text: '+${a.coinReward} ',
                                  children: [
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: CoinGlyph(size: 10),
                                    ),
                                  ],
                                ),
                                style: TextStyle(
                                    fontSize: 8, color: appColors.subtleText),
                              ),
                              const SizedBox(height: 4),
                            ] else if (!showProgress && !dimmed) ...[
                              Text('+${a.xpReward} XP',
                                  style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: appColors.subtleText)),
                              const SizedBox(height: 4),
                            ],
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: dimmed
                                    ? appColors.sectionBackground
                                    : rBg,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                a.rarity[0].toUpperCase() +
                                    a.rarity.substring(1),
                                style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w700,
                                    // Not rColor: the pill fill is that same
                                    // hue, so label-on-fill contrast collapsed
                                    // once tint() made the fill visible.
                                    // onSurface resolves to palette.primaryText.
                                    color: dimmed
                                        ? appColors.subtleText
                                        : cs.onSurface),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // SKELETON
  // ══════════════════════════════════════════════════════════════
  Widget _buildSkeleton(BuildContext context, {bool failed = false}) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (failed) ...[
            Center(
              child: Column(
                children: [
                  Text(
                    'Could not load your achievements',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface, fontSize: 16),
                  ),
                  TextButton(
                    onPressed: _retry,
                    child: const Text(
                      'Try again',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          const SkeletonBox(width: double.infinity, height: 120, radius: 12),
          const SizedBox(height: 10),
          const Row(children: [
            Expanded(child: SkeletonBox(width: double.infinity, height: 90, radius: 12)),
            SizedBox(width: 6),
            Expanded(child: SkeletonBox(width: double.infinity, height: 90, radius: 12)),
          ]),
          const SizedBox(height: 6),
          const Row(children: [
            Expanded(child: SkeletonBox(width: double.infinity, height: 70, radius: 12)),
            SizedBox(width: 6),
            Expanded(child: SkeletonBox(width: double.infinity, height: 70, radius: 12)),
          ]),
          const SizedBox(height: 6),
          const SkeletonBox(width: double.infinity, height: 80, radius: 12),
          const SizedBox(height: 20),
          ...List.generate(
              5,
              (_) => const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: SkeletonBox(width: double.infinity, height: 62, radius: 10),
                  )),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// SHARED SHEET WIDGETS
// ══════════════════════════════════════════════════════════════

class _Sheet extends StatelessWidget {
  final Widget child;
  const _Sheet({required this.child});

  @override
  Widget build(BuildContext context) {
    final appColors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: appColors.cardBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border.all(color: appColors.cardBorder, width: 0.5),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: AppColors.of(context).divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  final Widget iconWidget;
  final String title;
  final String subtitle;
  final AppColors appColors;
  final ColorScheme cs;

  const _SheetHeader({
    required this.iconWidget,
    required this.title,
    required this.subtitle,
    required this.appColors,
    required this.cs,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        iconWidget,
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface)),
            Text(subtitle,
                style: TextStyle(
                    fontSize: 11, color: appColors.subtleText)),
          ],
        ),
      ],
    );
  }
}

class _SheetStatRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final AppColors appColors;
  final ColorScheme cs;

  const _SheetStatRow({
    required this.label,
    required this.value,
    required this.color,
    required this.appColors,
    required this.cs,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label,
              style: TextStyle(
                  fontSize: 13, color: cs.onSurface)),
        ),
        Text(value,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: color)),
      ],
    );
  }
}

class _SheetMiniCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final AppColors appColors;
  final ColorScheme cs;

  const _SheetMiniCard({
    required this.label,
    required this.value,
    required this.color,
    required this.appColors,
    required this.cs,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.8,
                  color: color)),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(
                  fontSize: 10, color: appColors.subtleText)),
        ],
      ),
    );
  }
}