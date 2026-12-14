part of '../home_screen.dart';

/// What Profile knows, part by part. A null part was never answered by the
/// server or the saved copy, and is never painted as a default.
typedef ProfileParts = ({
  Map<String, dynamic>? profile,
  List<TeamStreak>? streaks,
  LevelInfo? level,
  int? workouts,
  int? buddies,
  List<Map<String, dynamic>>? favs,
});

const ProfileParts noProfileParts =
    (profile: null, streaks: null, level: null, workouts: null, buddies: null, favs: null);

/// What the page knows after a load: each part the server answered, else the
/// one known now (the saved copy or an earlier load). A null in [answered] is
/// a failed read, so a failing part never blocks the others.
@visibleForTesting
ProfileParts profileAfterLoad(ProfileParts shown, ProfileParts answered) => (
      profile: answered.profile ?? shown.profile,
      streaks: answered.streaks ?? shown.streaks,
      level: answered.level ?? shown.level,
      workouts: answered.workouts ?? shown.workouts,
      buddies: answered.buddies ?? shown.buddies,
      favs: answered.favs ?? shown.favs,
    );

/// Whether every part the page prints a name or a number from is known. Until
/// then it stays on the skeleton, so no default is painted. Favourites are not
/// needed: the Progress card shows a line instead of bars when it has none.
@visibleForTesting
bool profileReady(ProfileParts p) =>
    p.profile != null &&
    p.streaks != null &&
    p.level != null &&
    p.workouts != null &&
    p.buddies != null;

/// Whether one load answered every part. Only then is the saved copy written,
/// so it never holds a default or an incomplete list.
@visibleForTesting
bool profileComplete(ProfileParts answered) => profileReady(answered) && answered.favs != null;

/// Up to three buddy avatar ids from friend streaks, in list order, one per
/// buddy. Coach Max's team is left out, as it is from the active count.
@visibleForTesting
List<String?> streakBuddyAvatars(List<TeamStreak> streaks, String? uid) {
  final seen = <String>{};
  final out = <String?>[];
  for (final s in streaks) {
    if (s.isCoachMaxTeam) continue;
    for (final m in s.members) {
      if (m.userId == uid || m.isCoachMax || !seen.add(m.userId)) continue;
      out.add(m.avatarId);
      if (out.length == 3) return out;
    }
  }
  return out;
}

// Profile Page
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin, TabKeepAlive {
  @override
  AppTab get tab => AppTab.profile;

  /// _loadAll never shows the skeleton again, and the fade has already run.
  @override
  void refreshInBackground() => _loadAll();

  // The view rolls the easter egg on a show and cancels it on a hide.
  @override
  void onTabShown() => setState(() {});
  @override
  void onTabHidden() => setState(() {});

  ProfileParts _parts = noProfileParts;
  // The page builds only once [profileReady], so the fallbacks below are never
  // painted.
  Map<String, dynamic>? get _profile => _parts.profile;
  List<TeamStreak> get _allStreaks => _parts.streaks ?? const [];
  StreakSortMode get _streakSortMode => StreakSortMode.values.firstWhere(
        (e) => e.name == _parts.profile?['preferred_streak_sort'],
        orElse: () => StreakSortMode.highestCurrent,
      );
  /// Mirrors the dashboard's list so both entry points agree.
  List<TeamStreak> get _listStreaks => sortStreaks(_allStreaks, _streakSortMode);
  /// Total sortable streaks (friends only), independent of sort/filter mode.
  int get _streakCount => _allStreaks.where((s) => !s.isCoachMaxTeam).length;
  LevelInfo? get _levelInfo => _parts.level;
  int get _totalWorkouts => _parts.workouts ?? 0;
  int get _buddyCount => _parts.buddies ?? 0;
  /// Top 3 workout_category values for the CURRENT CALENDAR MONTH in the
  /// user's own local timezone, from get_favourite_categories (the RPC does
  /// the month + tz resolution server-side). Each row:
  /// {workout_category, category_count}. Empty is a normal state.
  List<Map<String, dynamic>> get _favouriteCategories => _parts.favs ?? const [];
  /// Achievements unlocked and in total, or null until a load answers. Not
  /// part of the saved copy: the card shows a plain row while it is null.
  ({int unlocked, int total})? _achievements;
  bool _isLoading = true;

  late AnimationController _fadeController;
  late Animation<double> _ringAnimation;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _ringAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.2, 1.0, curve: Curves.easeOut)),
    );
    _restoreSaved();
    _loadAll();
    EconomySync.instance.numbers.addListener(_onEconomyChanged);
  }

  /// xp or level changed. Shown, the tab keeps what it has, as before;
  /// hidden, it is refetched on a show once the data is more than 2 minutes
  /// old. A finished check-in marks it stale outright (applyFinishResult).
  void _onEconomyChanged() {
    if (!tabShown) markDirty({AppTab.profile});
  }

  @override
  void dispose() {
    EconomySync.instance.numbers.removeListener(_onEconomyChanged);
    _fadeController.dispose();
    super.dispose();
  }

  // ── data loading ──────────────────────────────────────────────

  /// First paint from the saved copy (same local day only: it carries streak
  /// numbers). A load that finished first wins.
  Future<void> _restoreSaved() async {
    final saved = await SavedCopy.read<Map<String, dynamic>>(
      SavedCopy.uid,
      'profile',
      maxAge: kSavedMaxAgeProfile,
      sameDay: true,
      parse: (d) {
        final m = d as Map<String, dynamic>;
        return {
          'profile': Map<String, dynamic>.from(m['profile'] as Map),
          'streaks': [
            for (final s in m['streaks'] as List)
              TeamStreak.fromSaved(Map<String, dynamic>.from(s as Map)),
          ],
          'level': LevelInfo.fromSaved(Map<String, dynamic>.from(m['level'] as Map)),
          'workouts': m['workouts'] as int,
          'buddies': m['buddies'] as int,
          'favs': [
            for (final f in m['favs'] as List) Map<String, dynamic>.from(f as Map),
          ],
        };
      },
    );
    // A load that already answered everything wins; one that answered only
    // some parts (or failed) leaves the rest to the saved copy.
    if (saved == null || !mounted || profileReady(_parts)) return;
    setState(() {
      _parts = profileAfterLoad((
        profile: saved['profile'] as Map<String, dynamic>,
        streaks: saved['streaks'] as List<TeamStreak>,
        level: saved['level'] as LevelInfo,
        workouts: saved['workouts'] as int,
        buddies: saved['buddies'] as int,
        favs: saved['favs'] as List<Map<String, dynamic>>,
      ), _parts);
      _isLoading = false;
    });
    _fadeController.forward();
  }

  void _retry() {
    setState(() => _isLoading = true);
    _loadAll();
  }

  Future<void> _loadAll() => refreshState.track(() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null) return;

      // Each read answers null when it fails: one failing part never blocks
      // the others, and no error is left unobserved. Offline is expected;
      // anything else is sent to Crashlytics as a non-fatal.
      Future<T?> part<T>(String label, Future<T> read) =>
          read.then<T?>((v) => v, onError: (Object e, StackTrace st) {
            if (kDebugMode) debugLog('⚠️ Profile read failed, kept as shown: $e');
            reportNonFatal(e, st, label);
            return null;
          });

      final (profile, streaks, level, workouts, friends, favs, achievements) = await (
        part<Map<String, dynamic>>(
            'profile_row',
            Supabase.instance.client
                .rpc('get_my_profile')
                .select('avatar_id, display_name, created_at, xp, level, preferred_streak_sort')
                .single()),
        part('profile_streaks', TeamStreakService().getAllUserStreaks(strict: true)),
        part('profile_level', LevelService().getLevelInfo()),
        part('profile_workouts', WorkoutService().completedWorkoutCount(uid)),
        part('profile_buddies', FriendService().getFriends(strict: true)),
        part<List<Map<String, dynamic>>>(
            'profile_favs',
            Supabase.instance.client
                .rpc('get_favourite_categories', params: {'p_user_id': uid}).then((r) =>
                    [for (final f in r as List) Map<String, dynamic>.from(f as Map)])),
        part('profile_achievements', AchievementService().getAll(strict: true)),
      ).wait;

      if (!mounted) return;

      // Coach Max's team means a real account never has no streaks, so an
      // empty list is a failed read too.
      final answered = (
        profile: profile,
        streaks: streaks == null || streaks.isEmpty ? null : streaks,
        level: level,
        workouts: workouts,
        buddies: friends?.length,
        favs: favs,
      );
      setState(() {
        _parts = profileAfterLoad(_parts, answered);
        // The catalogue is never empty, so an empty list is a failed read.
        if (achievements != null && achievements.isNotEmpty) {
          _achievements = (
            unlocked: achievements.where((a) => a.isUnlocked).length,
            total: achievements.length,
          );
        }
        _isLoading = false;
      });

      if (profileComplete(answered)) {
        unawaited(SavedCopy.write(SavedCopy.uid, 'profile', {
          'profile': answered.profile,
          'streaks': [for (final s in answered.streaks!) s.toSaved()],
          'level': answered.level!.toSaved(),
          'workouts': answered.workouts,
          'buddies': answered.buddies,
          'favs': answered.favs,
        }, zone: profileZone));
      } else {
        refreshState.failed(); // retried on the next show
      }
    } catch (e, st) {
      if (kDebugMode) debugLog('❌ ProfilePage._loadAll: $e');
      reportNonFatal(e, st, 'profile_load');
      refreshState.failed(); // retried on the next show
      if (mounted) setState(() => _isLoading = false);
    } finally {
      // Every exit runs the fade, so a pull-to-refresh that reset it never
      // leaves the XP ring at 0%.
      await Future.delayed(const Duration(milliseconds: 50));
      if (mounted) _fadeController.forward();
    }
  });

  int get _bestStreak => _allStreaks.isEmpty
      ? 0
      : _allStreaks.map((s) => s.bestStreak).reduce((a, b) => a > b ? a : b);

  // ══════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    super.build(context); // keep-alive
    if (_isLoading) return _buildSkeleton();
    // Nothing known yet and the load failed: the skeleton with a retry, never defaults.
    if (!profileReady(_parts)) return _buildSkeleton(failed: true);

    final profile = _profile!;
    return ProfileView(
      name: profile['display_name'] as String? ?? 'User',
      year: formatYear(profile['created_at'] as String?),
      avatarId: profile['avatar_id'] as String? ?? 'lion',
      level: _levelInfo!,
      ring: _ringAnimation,
      bestStreak: _bestStreak,
      workouts: _totalWorkouts,
      buddies: _buddyCount,
      favs: _favouriteCategories,
      activeStreaks: _streakCount,
      buddyAvatars: streakBuddyAvatars(
          _listStreaks, Supabase.instance.client.auth.currentUser?.id),
      achievements: _achievements,
      accent: context.watch<AccentThemeProvider>().palette,
      shown: tabShown,
      onOpen: _open,
      onLogout: _logOut,
      onRefresh: () async {
        _fadeController.reset();
        await _loadAll();
      },
    );
  }

  /// Return the push/show future so the view's guard holds until it is closed.
  Future<void> _open(ProfileDestination d) async {
    Future<void> push(Widget page) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    switch (d) {
      case ProfileDestination.wardrobe:
        final saved = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => const WardrobePage()),
        );
        if (saved == true) {
          _fadeController.reset();
          _loadAll();
        }
      case ProfileDestination.calendar:
        await push(const WorkoutHistoryPage());
      case ProfileDestination.allStreaks:
        await showDialog(
          context: context,
          builder: (_) => _AllStreaksDialog(streaks: _listStreaks),
        );
      case ProfileDestination.achievements:
        await push(achievements_page.AchievementsPage());
      case ProfileDestination.notifications:
        await push(const NotificationSettingsPage());
      case ProfileDestination.accentTheme:
        await _showAccentThemePicker(context);
      case ProfileDestination.help:
        await push(const HelpSupportPage());
      case ProfileDestination.account:
        await push(const AccountPage());
      case ProfileDestination.chat:
        await push(const ChatSettingsPage());
    }
  }

  Future<void> _showAccentThemePicker(BuildContext context) {
    final provider = context.read<AccentThemeProvider>();
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final appColors = AppColors.of(context);
        return Container(
          decoration: BoxDecoration(
            color: appColors.cardBackground,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle
              Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                  color: appColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Accent Theme',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 20),
              // Every skin's label, blurb and swatch comes off its palette —
              // adding an accent never touches this screen again.
              for (final theme in AccentTheme.values) ...[
                if (theme != AccentTheme.values.first)
                  const SizedBox(height: 10),
                _accentOption(ctx, provider, theme),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _accentOption(
    BuildContext ctx,
    AccentThemeProvider provider,
    AccentTheme theme,
  ) {
    final palette = AccentPalette.forTheme(theme);
    final isSelected = provider.accentTheme == theme;
    final appColors = AppColors.of(ctx);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        provider.setAccentTheme(theme);
        Navigator.pop(ctx);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected
              ? appColors.avatarRing.withValues(alpha: 0.1)
              : appColors.sectionBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? appColors.avatarRing : appColors.cardBorder,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: palette.swatch,
                border: Border.all(color: appColors.cardBorder),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    palette.name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? appColors.avatarRing
                          : Theme.of(ctx).colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    palette.description,
                    style: TextStyle(fontSize: 12, color: appColors.subtleText),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Icon(Icons.check_circle, color: appColors.avatarRing, size: 22),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // LOG OUT
  // ══════════════════════════════════════════════════════════════
  Future<void> _logOut() async {
    HapticFeedback.mediumImpact();
    // AuthService.signOut releases this handset's FCM token while the user is
    // still signed in, ends the Supabase session and clears the Google
    // session so the account picker shows again.
    await AuthService().signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen()),
      (route) => false,
    );
  }

  // ══════════════════════════════════════════════════════════════
  // SKELETON — shown while data loads, in the layout of the real page
  // ══════════════════════════════════════════════════════════════
  Widget _buildSkeleton({bool failed = false}) {
    final appColors = AppColors.of(context);
    return Scaffold(
      backgroundColor: appColors.sectionBackground,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, ProfileView.headerTop, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    SkeletonBox.circle(size: 98),
                    SizedBox(width: 16),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(width: 120, height: 20, radius: 6),
                        SizedBox(height: 8),
                        SkeletonBox(width: 90, height: 14, radius: 6),
                        SizedBox(height: 10),
                        SkeletonBox(width: 100, height: 26, radius: 13),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (failed) ...[
                Center(
                  child: Column(
                    children: [
                      Text(
                        'Could not load your profile',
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
              const SkeletonBox(width: double.infinity, height: 44, radius: 16),
              const SizedBox(height: 20),
              const SkeletonBox(width: double.infinity, height: 52, radius: 12),
              const SizedBox(height: 16),
              const SkeletonBox(width: double.infinity, height: 150, radius: 20),
              const SizedBox(height: 14),
              const SkeletonBox(width: double.infinity, height: 72, radius: 20),
              const SizedBox(height: 14),
              const SkeletonBox(width: double.infinity, height: 72, radius: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where a Profile tap leads. The page maps each one to its route, dialog or
/// sheet; the view only reports which.
enum ProfileDestination { wardrobe, calendar, allStreaks, achievements, notifications, accentTheme, help, account, chat }

/// The loaded Profile screen: header, Activity/Settings switcher and the
/// background. Owns the switcher and the easter egg; navigation goes out
/// through [onOpen].
class ProfileView extends StatefulWidget {
  final String name;
  final String year;
  final String avatarId;
  final LevelInfo level;
  final Animation<double> ring;
  final int bestStreak;
  final int workouts;
  final int buddies;
  final List<Map<String, dynamic>> favs;
  final int activeStreaks;
  final List<String?> buddyAvatars;
  final ({int unlocked, int total})? achievements;
  final AccentPalette accent;

  /// Whether the Profile tab is on screen. Turning true rolls the easter egg;
  /// turning false cancels it.
  final bool shown;

  /// The easter egg roll. Tests pass their own.
  final bool Function()? roll;

  /// The Chat row in Settings. Tests set it; the app uses the flag.
  final bool showChat;
  final Future<void> Function(ProfileDestination) onOpen;
  final Future<void> Function() onLogout;
  final Future<void> Function() onRefresh;

  const ProfileView({
    super.key,
    required this.name,
    required this.year,
    required this.avatarId,
    required this.level,
    required this.ring,
    required this.bestStreak,
    required this.workouts,
    required this.buddies,
    required this.favs,
    required this.activeStreaks,
    required this.buddyAvatars,
    required this.achievements,
    required this.accent,
    required this.shown,
    required this.onOpen,
    required this.onLogout,
    required this.onRefresh,
    this.roll,
    @visibleForTesting this.showChat = kShowChatEntryPoints,
  });

  /// Space above the avatar, under the status bar.
  static const headerTop = 16.0;
  static const _avatarBox = 98.0;
  static const _side = 20.0;

  /// Easter egg runs this app session. It plays at most once.
  @visibleForTesting
  static int eggRuns = 0;

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> with SingleTickerProviderStateMixin {
  static final _random = math.Random();
  bool _settings = false;
  final _once = RunOnce();
  late final AnimationController _egg = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (ProfileBackdropPainter.eggSeconds * 1000).round()),
  );
  Timer? _eggWait;

  @override
  void initState() {
    super.initState();
    if (widget.shown) _rollEgg();
  }

  @override
  void didUpdateWidget(ProfileView old) {
    super.didUpdateWidget(old);
    if (widget.shown && !old.shown) _rollEgg();
    if (!widget.shown && old.shown) _cancelEgg();
  }

  @override
  void dispose() {
    _eggWait?.cancel();
    _egg.dispose();
    _once.dispose();
    super.dispose();
  }

  /// One in 30 per open, after 1.5 s, unless reduced motion is on or it has
  /// already played this session.
  void _rollEgg() {
    if (ProfileView.eggRuns > 0) return;
    if (!(widget.roll?.call() ?? _random.nextInt(30) == 0)) return;
    _eggWait?.cancel();
    _eggWait = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted || ProfileView.eggRuns > 0 || MediaQuery.disableAnimationsOf(context)) return;
      ProfileView.eggRuns++;
      _egg.forward(from: 0);
    });
  }

  /// Back to the still state: the screen was left or the tab changed.
  void _cancelEgg() {
    _eggWait?.cancel();
    _egg.reset();
  }

  /// A pushed page covers the screen while the tab still counts as shown, so
  /// the egg is cancelled rather than played unseen.
  void _open(ProfileDestination d) {
    _cancelEgg();
    _once.run(() => widget.onOpen(d));
  }

  void _setTab(bool settings) {
    if (settings == _settings) return;
    HapticFeedback.selectionClick();
    _cancelEgg();
    setState(() => _settings = settings);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final tier = tierForLevel(widget.level.level);
    final topInset = MediaQuery.paddingOf(context).top;
    // The shell's Scaffold has extendBody, so this padding already holds the
    // floating nav bar's height (and the safe area under it).
    final navTop = MediaQuery.paddingOf(context).bottom;
    const half = ProfileView._avatarBox / 2;

    return Scaffold(
      backgroundColor: c.sectionBackground,
      body: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: ProfileBackdropPainter(
                  color: tier.color,
                  avatarCentre: Offset(ProfileView._side + half, topInset + ProfileView.headerTop + half),
                  egg: _egg,
                ),
              ),
            ),
          ),
          Column(
            children: [
              SizedBox(height: topInset + ProfileView.headerTop),
              _header(c, tier),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _switcher(c),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: widget.onRefresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    // Settings also clears the pinned Log Out button.
                    padding: EdgeInsets.fromLTRB(16, 0, 16, navTop + (_settings ? 84 : 24)),
                    children: _settings ? _settingsTab(c) : _activityTab(c, tier),
                  ),
                ),
              ),
            ],
          ),
          if (_settings)
            Positioned(
              left: 16,
              right: 16,
              bottom: navTop + 16,
              child: LogoutButton(onLogout: widget.onLogout),
            ),
        ],
      ),
    );
  }

  // ── header ────────────────────────────────────────────────────
  Widget _header(AppColors c, TierStyle tier) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final onTier = c.readableForeground(tier.color);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ProfileView._side),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _open(ProfileDestination.wardrobe),
            child: SizedBox.square(
              dimension: ProfileView._avatarBox,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  SizedBox.expand(
                    child: AnimatedBuilder(
                      animation: widget.ring,
                      builder: (context, _) => CircularProgressIndicator(
                        value: widget.level.progressPercent * widget.ring.value,
                        strokeWidth: 4,
                        backgroundColor: tier.color.withValues(alpha: 0.2),
                        valueColor: AlwaysStoppedAnimation<Color>(tier.color),
                      ),
                    ),
                  ),
                  Container(
                    width: 86, height: 86,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: c.claySurface),
                    child: Center(
                      child: UserAvatar(
                        avatarId: widget.avatarId,
                        size: 86,
                        bare: true,
                        animated: true,
                        semanticLabel: '',
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -4, right: -4,
                    child: Container(
                      width: 30, height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tier.color,
                        border: Border.all(color: c.sectionBackground, width: 2),
                        boxShadow: [BoxShadow(color: tier.color.withValues(alpha: 0.5), blurRadius: 8)],
                      ),
                      child: Center(
                        child: Text(
                          '${widget.level.level}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: onTier),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.name,
                  style: TextStyle(color: onSurface, fontSize: 22, fontWeight: FontWeight.w800),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'Member since ${widget.year}',
                  style: TextStyle(color: c.subtleText, fontSize: 13),
                ),
                const SizedBox(height: 8),
                _tierChip(c, tier),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tierChip(AppColors c, TierStyle tier) {
    final fg = tier.solid ? c.readableForeground(tier.color) : tier.color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: tier.solid ? tier.color : tier.color.withValues(alpha: 0.12),
        border: tier.solid ? null : Border.all(color: tier.color, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(tier.icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            widget.level.title,
            style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  // ── switcher ──────────────────────────────────────────────────
  Widget _switcher(AppColors c) {
    Widget segment(String label, bool settings) {
      final active = settings == _settings;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _setTab(settings),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: active
                  ? BoxDecoration(
                      gradient: LinearGradient(
                        colors: [c.claySurfaceLight, c.claySurface],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: c.clayShadow(),
                    )
                  : BoxDecoration(borderRadius: BorderRadius.circular(12)),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: active ? c.readableForeground(c.claySurface) : c.inkMuted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Inset track: the page's darkest fill, one step below the section.
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [segment('Activity', false), segment('Settings', true)]),
    );
  }

  // ── cards ─────────────────────────────────────────────────────
  Widget _card(AppColors c, {required Widget child, VoidCallback? onTap, EdgeInsets? padding}) {
    final radius = BorderRadius.circular(20);
    return DecoratedBox(
      decoration: BoxDecoration(color: c.claySurface, borderRadius: radius, boxShadow: c.clayShadow()),
      // Clipped inside the decoration, so the ink stays in the corners and the
      // shadow is not cut.
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: padding ?? const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    );
  }

  TextStyle _cardTitle() => TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface,
      );

  Widget _chevron(AppColors c) => Icon(Icons.chevron_right_rounded, color: c.subtleText, size: 22);

  // ── Activity ──────────────────────────────────────────────────
  List<Widget> _activityTab(AppColors c, TierStyle tier) => [
        // IntrinsicHeight so the hairline dividers span the tallest block.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _statBlock(c, widget.bestStreak, 'Best streak')),
              Container(width: 1, color: c.divider),
              Expanded(child: _statBlock(c, widget.workouts, 'Workouts')),
              Container(width: 1, color: c.divider),
              Expanded(child: _statBlock(c, widget.buddies, 'Buddies')),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _progressCard(c),
        const SizedBox(height: 14),
        _streaksCard(c),
        const SizedBox(height: 14),
        _achievementsCard(c, tier),
      ];

  Widget _statBlock(AppColors c, int value, String caption) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CappedCount(
            value: value,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          Text(
            caption,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: c.subtleText),
          ),
        ],
      );

  Widget _progressCard(AppColors c) {
    final favs = widget.favs;
    return _card(
      c,
      onTap: () => _open(ProfileDestination.calendar),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Progress', style: _cardTitle())),
              Text('Calendar', style: TextStyle(fontSize: 13, color: c.subtleText)),
              _chevron(c),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'TOP THIS MONTH',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: c.subtleText,
            ),
          ),
          const SizedBox(height: 8),
          if (favs.isEmpty)
            Text('Nothing logged yet this month', style: TextStyle(fontSize: 13, color: c.subtleText))
          else
            for (int i = 0; i < favs.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _categoryRow(
                c,
                rank: i + 1,
                category: favs[i]['workout_category'] as String,
                count: (favs[i]['category_count'] as num).toInt(),
                topCount: (favs.first['category_count'] as num).toInt(),
              ),
            ],
        ],
      ),
    );
  }

  // Keys and labels mirror WorkoutSelectionModal._categoryDefs.
  static const _categoryLabels = {
    'strength': 'Strength',
    'cardio': 'Cardio',
    'hiit': 'HIIT',
    'yoga': 'Yoga / stretch',
    'outside': 'Outside',
    'sports': 'Sports',
    'swimming': 'Swimming',
    'cycling': 'Cycling',
    'martial_arts': 'Martial arts',
    'recovery': 'Recovery',
  };

  Widget _categoryRow(AppColors c,
      {required int rank, required String category, required int count, required int topCount}) {
    final color = rank == 1 ? widget.accent.gold : c.subtleText;
    return Row(
      children: [
        SizedBox(
          width: 16,
          child: Text('$rank', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _categoryLabels[category] ?? category,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(100),
                child: LinearProgressIndicator(
                  value: topCount == 0 ? 0.0 : count / topCount,
                  minHeight: 5,
                  backgroundColor: c.clayBg,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        CappedCount(
          value: count,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
        ),
      ],
    );
  }

  Widget _streaksCard(AppColors c) {
    const size = 28.0, step = 18.0;
    final avatars = widget.buddyAvatars;
    return _card(
      c,
      onTap: () => _open(ProfileDestination.allStreaks),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('All Streaks', style: _cardTitle()),
                const SizedBox(height: 2),
                Text('${widget.activeStreaks} active', style: TextStyle(fontSize: 13, color: c.subtleText)),
              ],
            ),
          ),
          if (avatars.isNotEmpty)
            SizedBox(
              width: size + step * (avatars.length - 1),
              height: size,
              child: Stack(
                children: [
                  for (var i = 0; i < avatars.length; i++)
                    Positioned(
                      left: step * i,
                      child: Container(
                        width: size, height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.claySurfaceLight,
                          border: Border.all(color: c.claySurface, width: 2),
                        ),
                        child: Center(
                          child: UserAvatar(avatarId: avatars[i], size: size - 4, bare: true, semanticLabel: ''),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(width: 8),
          _chevron(c),
        ],
      ),
    );
  }

  Widget _achievementsCard(AppColors c, TierStyle tier) {
    final a = widget.achievements;
    return _card(
      c,
      onTap: () => _open(ProfileDestination.achievements),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Achievements', style: _cardTitle())),
              if (a != null)
                Text('${a.unlocked} of ${a.total}', style: TextStyle(fontSize: 13, color: c.subtleText)),
              _chevron(c),
            ],
          ),
          if (a != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: LinearProgressIndicator(
                value: a.unlocked / a.total,
                minHeight: 4,
                backgroundColor: c.clayBg,
                valueColor: AlwaysStoppedAnimation<Color>(tier.color),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Settings ──────────────────────────────────────────────────
  List<Widget> _settingsTab(AppColors c) {
    Widget row(String label, ProfileDestination d, {Widget? trailing}) => InkWell(
          onTap: () => _open(d),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                if (trailing != null) ...[trailing, const SizedBox(width: 6)],
                _chevron(c),
              ],
            ),
          ),
        );
    Widget divider() => Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: c.divider);

    return [
      _card(
          c,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              row('Notifications', ProfileDestination.notifications),
              divider(),
              if (widget.showChat) ...[
                row('Chat', ProfileDestination.chat),
                divider(),
              ],
              row(
                'Accent Theme',
                ProfileDestination.accentTheme,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12, height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.accent.swatch,
                        border: Border.all(color: c.cardBorder),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(widget.accent.name, style: TextStyle(fontSize: 13, color: c.subtleText)),
                  ],
                ),
              ),
              divider(),
              row('Help & Support', ProfileDestination.help),
              divider(),
              row('Account', ProfileDestination.account),
            ],
          ),
      ),
    ];
  }
}
