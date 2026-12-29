part of '../home_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  int _selectedIndex = 2; // Start on Streaks (centre)

  // The shared header (AppHeaderScope): the dashboard loads its numbers and
  // decides when the motion plays; every tab but Profile shows it.
  late final HeaderMotion _headerMotion;
  final _headerAvatar = ValueNotifier<String?>(null);
  final _headerOnce = RunOnce();

  late PageController _tabPageController;
  final GlobalKey<_DashboardPageState> _dashboardKey = GlobalKey<_DashboardPageState>();

  late final List<Widget> _pages;
  AppLifecycleListener? _chatLife;
  final _invite = BuddyInviteOffer(); // one invite page at a time

  // A failed read leaves the dot as it is.
  void _loadBuddiesUnread() => ChatService.session.loadUnreadBuddyIds().ignore();

  @override
  void initState() {
    super.initState();
    _tabPageController = PageController(initialPage: 2);
    // Dashboard is the landing tab. Kept in sync on every tab change so a
    // buddy_checked_in push knows whether the dashboard's own realtime banner
    // is already visibly handling that event.
    LiveEventToast.dashboardTabActive = true;
    shownTab.value = AppTab.dashboard; // the other tabs pause and refresh by it
    // The saved header (seeded before Home built), only for its own user.
    // Claimed before the motion is built, as the motion reads its numbers.
    final seed = claimHeaderSeed(Supabase.instance.client.auth.currentUser?.id);
    _headerAvatar.value = seed?.avatar;
    _headerMotion = HeaderMotion(
      this,
      onSettled: () => _dashboardKey.currentState?._announceHeader(),
    );
    _pages = [
      const SchedulePage(),
      const FriendsPageModern(),
      DashboardPage(
        key: _dashboardKey,
        headerMotion: _headerMotion,
        headerAvatar: _headerAvatar,
        headerSeeded: seed?.numbers ?? false,
      ),
      const ShopPage(),
      const ProfilePage(),
    ];
    NotificationService.tabRequest.addListener(_openRequestedTab);
    NotificationService.workoutRequest.addListener(_openRequestedWorkout);
    InviteService.linkArrived.addListener(_offerPendingInvite);
    // The Buddies nav dot, before that tab is first built (D39).
    if (kShowChatEntryPoints) {
      buddiesUnread.value = false; // never the last account's dot
      _loadBuddiesUnread();
      _chatLife = AppLifecycleListener(onResume: _loadBuddiesUnread);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openRequestedTab();
      _openRequestedWorkout();
      _offerPendingInvite();
    });
  }

  /// A buddy invite link stored for this finished account (at launch, or one
  /// opened while the app runs): its page, once.
  void _offerPendingInvite() {
    if (!mounted) return;
    _invite.offer(context, (code) => BuddyInvitePage(code: code, myAvatarId: _headerAvatar.value));
  }

  /// A tapped push asked for a tab (see NotificationService.tabRequest).
  void _openRequestedTab() {
    final tab = NotificationService.tabRequest.value;
    if (tab == null || !mounted) return;
    NotificationService.tabRequest.value = null;
    _onTabChanged(tab);
  }

  /// A tapped workout push asked for that workout's page (see
  /// NotificationService.workoutRequest). Only a tap ever sets it.
  void _openRequestedWorkout() {
    if (!mounted) return;
    final id = NotificationService.takeWorkoutRequest();
    if (id == null) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => WorkoutPage(workoutId: id)));
  }

  /// The header's avatar.
  void _openProfile() => _onTabChanged(4);

  /// The header's coins pill. Coin history pops true to go to the Shop.
  void _openCoinHistory() => _headerOnce.run(() async {
    final goShop = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            CoinHistoryPage(initialBalance: _headerMotion.coinTarget),
      ),
    );
    if (goShop == true && mounted) _onTabChanged(3);
  });

  /// The Shop put another avatar on.
  void _reloadHeader() => _dashboardKey.currentState?._loadHeaderData();

  /// Leaving Profile: the avatar may have changed there (Wardrobe), and the
  /// header no longer opens the Wardrobe itself, so its data is read again.
  /// After the slide, so a jump that only crosses a tab on its way into
  /// Profile reads nothing.
  void _leftTab(int previous, int index) {
    if (previous != 4 || index == 4) return;
    Future.delayed(const Duration(milliseconds: 350), () {
      if (mounted && shownTab.value != AppTab.profile) {
        _dashboardKey.currentState?._loadHeaderData();
      }
    });
  }

  @override
  void dispose() {
    _chatLife?.dispose();
    ChatService.session = null; // the next sign-in gets its own (never built with the flag off)
    _headerOnce.dispose();
    NotificationService.workoutRequest.removeListener(_openRequestedWorkout);
    InviteService.linkArrived.removeListener(_offerPendingInvite);
    NotificationService.tabRequest.removeListener(_openRequestedTab);
    _tabPageController.dispose();
    LiveEventToast.dashboardTabActive = false;
    // shownTab is left as it is: a new shell sets it in initState, and
    // clearing it here could undo that if the new one is built first.
    _headerMotion.dispose();
    _headerAvatar.dispose();
    HeaderMotion.session = null; // next sign-in sweeps again
    super.dispose();
  }

  void _onTabChanged(int index) {
    final previousIndex = _selectedIndex;

    setState(() {
      _selectedIndex = index;
    });
    LiveEventToast.dashboardTabActive = index == 2;
    shownTab.value = AppTab.values[index];
    _leftTab(previousIndex, index);

    // Animate tab PageView if not already on the right page
    if (_tabPageController.hasClients &&
        _tabPageController.page?.round() != index) {
      _tabPageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }

    // The kept-alive dashboard decides for itself whether to refetch.
    if (index == 2 && previousIndex != 2) {
      _dashboardKey.currentState?._onTabShown();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.watch<AccentThemeProvider>().palette.background,
      extendBody: true,
      body: AppHeaderScope(
        motion: _headerMotion,
        avatarId: _headerAvatar,
        onAvatarTap: _openProfile,
        onCoinsTap: _openCoinHistory,
        onAvatarChanged: _reloadHeader,
        child: PageView(
          controller: _tabPageController,
          physics: const PageScrollPhysics(),
          onPageChanged: (index) {
            if (index != _selectedIndex) {
              final previousIndex = _selectedIndex;
              setState(() => _selectedIndex = index);
              LiveEventToast.dashboardTabActive = index == 2;
              shownTab.value = AppTab.values[index];
              _leftTab(previousIndex, index);
              if (index == 2) _dashboardKey.currentState?._onTabShown();
            }
          },
          // A hidden tab's animations stop (a spinner left by a load that was
          // in flight when it hid). The dashboard keeps its own rules (D9).
          children: [
            for (var i = 0; i < _pages.length; i++)
              i == 2
                  ? _pages[i]
                  : TickerMode(enabled: i == _selectedIndex, child: _pages[i]),
          ],
        ),
      ),
      bottomNavigationBar: GymBuddyNavBar(
        selectedIndex: _selectedIndex,
        onTabSelected: _onTabChanged,
      ),
    );
  }
}
