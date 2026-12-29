part of '../home_screen.dart';

/// Home's side of "Your climb": who is on it, the filter, the Custom picker
/// and my stars.
extension _HomeClimb on _DashboardPageState {
  /// "Your climb" over Home: the wheel's people on a mountain.
  Future<void> _showClimb() {
    HapticFeedback.mediumImpact();
    _climbNote = null;
    return showHomeSheet<void>(
      context,
      (sheet) => ListenableBuilder(
        listenable: Listenable.merge([_changes, _sortCtl]),
        builder: (_, _) => _buildClimb(sheet),
      ),
    );
  }

  Widget _buildClimb(BuildContext sheet) {
    Climber climber(TeamStreak s) => (buddy: _wheelBuddy(s), days: s.currentStreak);
    final hasBuddies = _allStreaks.any((s) => !s.isCoachMaxTeam);
    // With nobody to star yet, there is somebody to find first.
    final star = _streakSortMode == StreakSortMode.favorites && hasBuddies;
    final failed = _sortCtl.statusIsFailure;
    final note = _climbNote ??
        (failed || _sortCtl.statusLine == kStreakSortSaving
            ? (text: _sortCtl.statusLine!, failed: failed)
            : null);
    return ClimbSheet(
      buddies: [
        for (final s in climbOrder(wheelBuddies(_allStreaks, _streakSortMode))) climber(s),
      ],
      coachMax: _allStreaks.where((s) => s.isCoachMaxTeam).map(climber).firstOrNull,
      emptyLabel: star ? 'Star a buddy' : 'Add a buddy',
      note: note == null
          ? null
          : (
              text: note.text,
              color: note.failed ? kStreakSortFailColor : SceneColors.softText,
            ),
      gone: _flight.inAir.value,
      wave: _climbWave,
      onTap: (streakId, face) {
        HapticFeedback.selectionClick();
        _flyToRing(streakId, face);
        _keepFocusOn(_allStreaks.where((s) => s.id == streakId).firstOrNull?.teamId);
        Navigator.pop(sheet);
      },
      onEmpty: () {
        if (star) {
          _showStarList();
        } else {
          Navigator.pop(sheet);
          _goToBuddies();
        }
      },
      onFilter: _chooseClimbers,
    );
  }

  /// The tapped face goes from the mountain into the ring, also when it is the
  /// one Home shows already.
  void _flyToRing(String streakId, Rect from) {
    final wheel = _wheelKey.currentContext;
    final streak = _allStreaks.where((s) => s.id == streakId).firstOrNull;
    if (wheel == null || streak == null) return;
    // A short phone scrolls Home: the whole ring has to be in view.
    Scrollable.maybeOf(wheel)?.position.jumpTo(0);
    if (_reduceMotion) return;
    final ring = wheel.size!.height - BuddyWheel.over - BuddyWheel.under;
    _flight.start(
      streakId,
      from: from,
      to: _ringDisc,
      face: Theme(
        data: Theme.of(context).copyWith(extensions: [nightColors]),
        child: WheelFace(
          buddy: _wheelBuddy(streak),
          disc: BuddyWheel.discOf(ring),
          art: BuddyWheel.artOf(ring),
          coachMaxFace: coachMaxWheelFace,
        ),
      ),
    );
  }

  /// Where the disc in the ring is on the screen, null while it is not there.
  Rect? _ringDisc() {
    final wheel = _wheelKey.currentContext?.findRenderObject() as RenderBox?;
    if (wheel == null || !wheel.attached || !wheel.hasSize) return null;
    final ring = wheel.size.height - BuddyWheel.over - BuddyWheel.under;
    final disc = BuddyWheel.discOf(ring);
    return Rect.fromCenter(
      center: wheel.localToGlobal(Offset(wheel.size.width / 2, BuddyWheel.over + ring / 2)),
      width: disc,
      height: disc,
    );
  }

  /// The scene's lights: today's check-ins of the streak on screen, as the
  /// ring reads them. None on an "Add Buddy" slot or before the first load.
  SceneLights _sceneLights(bool dark) {
    if (_allStreaks.isEmpty) return kNoLights;
    final streak = _focusedOf(_wheelItems());
    if (streak is! TeamStreak) return kNoLights;
    final myId = _supabase.auth.currentUser?.id;
    bool isIn(String? id) => streak.todayCheckIns.any((ci) => ci.userId == id);
    final buddy = _buddyOf(streak);
    final buddyIn = buddy != null && isIn(buddy.userId);
    return (
      me: myId != null && isIn(myId) ? _memberColor(myId) : null,
      buddy: !buddyIn || dark
          ? null
          : buddy.isCoachMax
              ? SceneColors.coachMax
              : _memberColor(buddy.userId),
      label: sceneLabel(
        meIn: isIn(myId),
        buddy: buddy == null ? null : _getDisplayName(streak),
        buddyIn: buddyIn,
      ),
    );
  }

  /// _onTabChanged moves the PageView and the nav bar's highlight.
  void _goToBuddies() {
    HapticFeedback.selectionClick();
    context.findAncestorStateOfType<_HomeScreenState>()?._onTabChanged(1);
  }

  ClimbFace _faceOf(TeamStreak streak) {
    final buddy = _buddyOf(streak);
    return (
      avatarId: buddy?.avatarId ?? 'avatar_1',
      ring: _memberColor(buddy?.userId ?? ''),
    );
  }

  /// Who [mode] would put on the climb. Custom that was never set up: nobody.
  List<TeamStreak> _climbersOf(StreakSortMode mode) =>
      mode != StreakSortMode.custom || _streakSortMode == mode
          ? wheelBuddies(_allStreaks, mode)
          : _savedCustomOrder.isEmpty
              ? const []
              : wheelBuddies(inCustomOrder(_allStreaks, _savedCustomOrder), mode);

  /// The filter sheet over the climb. A choice shows at once, the save comes
  /// after; Custom has its own picker, and is saved when that is.
  Future<void> _chooseClimbers() async {
    const modes = StreakSortMode.values;
    final picked = await showClimbFilter(context, [
      for (final mode in modes)
        (
          title: mode.displayName,
          subtitle: mode.description,
          selected: mode == _streakSortMode,
          buddies: [
            for (final s in _climbersOf(mode)) (name: _getDisplayName(s), face: _faceOf(s)),
          ],
        ),
    ]);
    if (picked == null || !mounted) return;
    _update(() => _climbNote = null);
    final mode = modes[picked];
    if (mode == StreakSortMode.custom) return _pickCustom();
    _update(() => _climbWave++);
    final changesOrder = streakSortChangesOrder(_allStreaks, _streakSortMode, mode);
    unawaited(_sortCtl.choose(mode));
    // The wheel goes back to the first buddy only if the order really changes.
    if (changesOrder) _toFirstBuddy();
  }

  void _toFirstBuddy() {
    _update(() => _currentCarouselIndex = 0);
    if (_carouselController.hasClients) _carouselController.jumpToPage(10080);
  }

  Future<void> _pickCustom() async {
    final buddies = _allStreaks.where((s) => !s.isCoachMaxTeam).toList();
    if (buddies.isEmpty) {
      _update(() => _climbNote = (text: 'Add some workout buddies first!', failed: false));
      return;
    }
    final current = _climbersOf(StreakSortMode.custom);
    final picked = await Navigator.push<List<TeamStreak>>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomStreakSelector(
          availableStreaks: buddies,
          currentSelection: current.isEmpty ? null : current,
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;

    // On screen at once, then saved, both the filter and the order.
    final order = [for (final s in picked) s.teamId];
    _update(() {
      _allStreaks = inCustomOrder(_allStreaks, order);
      _climbWave++;
    });
    final save = _sortCtl.choose(StreakSortMode.custom, customOrder: order);
    _toFirstBuddy();
    final saved = await save;
    if (!mounted) return;
    _update(() {
      if (saved) _savedCustomOrder = order;
      _climbNote = saved
          ? (text: 'Custom order saved!', failed: false)
          : (text: "Couldn't save your Custom order.", failed: true);
    });
    await _loadStreakData(showLoading: false);
  }

  bool _isStarred(TeamStreak streak) => _favOverrides[streak.id] ?? streak.isFavorite;

  /// All my buddies with their stars, over the climb.
  Future<void> _showStarList() async {
    var changed = false;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => StarList(
          buddies: [
            for (final s in sortStreaks(_allStreaks, StreakSortMode.highestCurrent))
              (
                streakId: s.id,
                name: _getDisplayName(s),
                avatarId: _buddyOf(s)?.avatarId ?? 'avatar_1',
                streak: s.currentStreak,
                starred: _isStarred(s),
              ),
          ],
          onStar: (streakId, on) async {
            final streak = _allStreaks.where((s) => s.id == streakId).firstOrNull;
            final saved = streak != null && await _setStar(streak, on);
            return saved && (changed = true);
          },
        ),
      ),
    );
    if (changed && mounted) await _reloadAfterStar();
  }

  /// Sets my star: shown at once (an override over the loaded value), and on
  /// the wheel and the climb once it is saved. Answers whether it was.
  Future<bool> _setStar(TeamStreak streak, bool on) async {
    if (_supabase.auth.currentUser == null) return false;
    final id = streak.id;
    _update(() => _favOverrides[id] = on);
    try {
      await _teamStreakService.setStar(streak.teamId, on: on);
    } catch (e) {
      debugLog('❌ Error saving a star: $e');
      if (mounted) _update(() => _favOverrides.remove(id));
      return false;
    }
    markStale({AppTab.profile}); // its All Streaks follows Favorites
    if (!mounted) return true;
    final focused = _focusedOf(_wheelItems()) as TeamStreak?;
    _update(() => _allStreaks = [
          for (final s in _allStreaks) s.id == id ? s.starred(on) : s,
        ]);
    _keepFocusOn(focused?.teamId);
    return true;
  }

  /// The save landed, so a failed reload is not a failed star.
  Future<void> _reloadAfterStar() async {
    try {
      await _loadStreakData(showLoading: false);
    } catch (e) {
      debugLog('⚠️ Reload after a star failed: $e');
    }
    if (!mounted) return;
    // Dropped once the loaded row agrees; a reload that missed keeps it.
    _update(() => _favOverrides.removeWhere(
        (id, on) => _allStreaks.any((s) => s.id == id && s.isFavorite == on)));
  }

  /// The star on the ring.
  Future<void> _toggleFavorite(TeamStreak streak) async {
    HapticFeedback.mediumImpact();
    if (await _setStar(streak, !_isStarred(streak))) return _reloadAfterStar();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Failed to update favorite')),
    );
  }
}
