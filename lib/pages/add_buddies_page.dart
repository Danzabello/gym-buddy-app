import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../home/scene_colors.dart';
import '../services/achievement_service.dart';
import '../services/friend_service.dart';
import '../theme/app_theme.dart';
import '../utils/run_once.dart';
import '../widgets/achievement_toast.dart';
import '../widgets/midnight_background.dart';
import '../widgets/midnight_dialog.dart';
import '../widgets/status_toast.dart';
import '../widgets/user_avatar.dart';

/// Search for new people by username, answer requests, add somebody
/// recommended, or invite somebody who is not here yet: behind the + of the
/// Buddies header. Midnight on every skin (dev/buddies_mountain_spec.md); its
/// toasts are the app's own.
class AddBuddiesPage extends StatefulWidget {
  const AddBuddiesPage({super.key, required this.onInvite});

  /// Shares an invite link.
  final Future<void> Function() onInvite;

  @override
  State<AddBuddiesPage> createState() => _AddBuddiesPageState();
}

class _AddBuddiesPageState extends State<AddBuddiesPage> {
  final FriendService _friendService = FriendService();
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _pendingRequests = [];
  List<Map<String, dynamic>> _searchResults = [];
  List<Map<String, dynamic>> _recommended = [];

  /// Whom I asked while this page is open, or had already. The search does not
  /// say, so anybody else still reads "Add".
  final _requested = <String>{};

  /// What came of the last accept or decline.
  String? _answered;

  bool _isLoading = true;
  bool _requestsFailed = false;
  bool _isSearching = false;
  bool _searchFailed = false;
  Timer? _typing;
  String? _sendingRequestTo;
  String? _processingRequestId;
  final _once = RunOnce();

  @override
  void initState() {
    super.initState();
    _loadRequests();
    _loadRecommended();
  }

  @override
  void dispose() {
    _once.dispose();
    _typing?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// A failed read keeps the requests that are shown.
  Future<void> _loadRequests() async {
    final pending = await _friendService
        .getPendingRequests(strict: true)
        .then<List<Map<String, dynamic>>?>((v) => v, onError: (_) => null);
    if (!mounted) return;
    setState(() {
      _pendingRequests = pending ?? _pendingRequests;
      _requestsFailed = pending == null;
      _isLoading = false;
    });
  }

  /// Nobody to recommend, or a failed read: no section.
  Future<void> _loadRecommended() async {
    final people = await _friendService
        .recommendedBuddies()
        .then<List<Map<String, dynamic>>?>((v) => v, onError: (_) => null);
    if (mounted && people != null) setState(() => _recommended = people);
  }

  /// Gone at once; back in its place when it could not be saved.
  Future<void> _hide(Map<String, dynamic> person) async {
    final at = _recommended.indexOf(person);
    setState(() => _recommended = [..._recommended]..remove(person));
    try {
      await _friendService.hideRecommendedBuddy(person['id']);
    } catch (_) {
      if (!mounted) return;
      setState(() => _recommended = [..._recommended]..insert(at.clamp(0, _recommended.length), person));
      showClayToast(context, StatusKind.danger, "Couldn't hide ${person['username']}. Try again later.");
    }
  }

  void _retryRequests() {
    setState(() => _isLoading = true);
    _loadRequests();
  }

  /// Searches once the typing stops: every search counts for the limit.
  void _typed(String text) {
    _typing?.cancel();
    final searching = text.trim().isNotEmpty;
    setState(() {
      _searchResults = [];
      _searchFailed = false;
      _isSearching = searching;
    });
    if (searching) _typing = Timer(const Duration(milliseconds: 400), () => _searchUsers(text));
  }

  Future<void> _searchUsers(String text) async {
    final results = await _friendService
        .searchUsers(text)
        .then<List<Map<String, dynamic>>?>((v) => v, onError: (_) => null);
    // Typed on since: the answer is for the old text.
    if (!mounted || _searchController.text != text) return;
    setState(() {
      _searchResults = results ?? [];
      _searchFailed = results == null;
      _isSearching = false;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _typed('');
  }

  Future<void> _sendFriendRequest(String friendId, String displayName) async {
    setState(() => _sendingRequestTo = friendId);
    final result = await _friendService.sendFriendRequest(friendId);
    if (!mounted) return;
    setState(() {
      _sendingRequestTo = null;
      if (result == FriendRequestResult.sent || result == FriendRequestResult.requestPending) {
        _requested.add(friendId);
      }
    });

    switch (result) {
      case FriendRequestResult.sent:
        HapticFeedback.mediumImpact();
        showClayToast(context, StatusKind.success, 'Buddy request sent.',
            icon: Icons.check_circle);
        _clearSearch();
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

  Future<void> _acceptRequest(String requestId, String name) async {
    setState(() => _processingRequestId = requestId);
    final success = await _friendService.acceptFriendRequest(requestId);
    if (!mounted) return;
    setState(() {
      _processingRequestId = null;
      if (success) {
        _answered = '$name is your buddy now';
        _pendingRequests = [for (final r in _pendingRequests) if (r['id'] != requestId) r];
      }
    });

    if (success) {
      HapticFeedback.heavyImpact();
      showClayToast(context, StatusKind.success, 'Buddy added.',
          icon: Icons.celebration);
      await _loadRequests();
      final results =
          await AchievementService().checkSocialAchievements();
      if (mounted) AchievementToast.show(context, results);
    } else {
      _answerFailed('accept');
    }
  }

  /// The request may be gone by now, so they are read again.
  void _answerFailed(String verb) {
    showClayToast(
        context, StatusKind.danger, "Couldn't $verb the request. Check your internet and try again.");
    _loadRequests();
  }

  Future<void> _declineRequest(String requestId, String name) async {
    final confirmed = await confirmOnMidnight(
      context,
      title: 'Decline request',
      question: 'Are you sure you want to decline this buddy request?',
      confirm: 'Decline',
    );
    if (!confirmed || !mounted) return;

    setState(() => _processingRequestId = requestId);
    final declined = await _friendService.declineFriendRequest(requestId);
    if (!mounted) return;
    setState(() {
      _processingRequestId = null;
      if (declined) {
        _answered = 'You declined the request from $name';
        _pendingRequests = [for (final r in _pendingRequests) if (r['id'] != requestId) r];
      }
    });
    declined ? _loadRequests() : _answerFailed('decline');
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: midnightTheme(context),
        child: MidnightBackground(child: Builder(builder: _page)),
      );

  Widget _page(BuildContext context) {
    final searching = _searchController.text.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: MidnightColors.text,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        titleSpacing: 0,
        title: const Text(
          'Add buddies',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: MidnightColors.text),
        ),
      ),
      // Tried again, only the card waits.
      body: _isLoading && !_requestsFailed
          ? const Center(child: _Busy('Loading your buddy requests'))
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                _searchField(),
                const SizedBox(height: 24),
                if (searching) ...[
                  if (_isSearching)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: _Busy('Searching')),
                    )
                  else if (_searchFailed)
                    _failed("Couldn't search", () => _typed(_searchController.text))
                  else if (_searchResults.isNotEmpty)
                    ..._searchResults.map(_searchResultCard)
                  else
                    const _Note(title: 'No user found', lines: ['Search by exact username']),
                ] else ...[
                  _requestsHeader(context),
                  const SizedBox(height: 12),
                  // After an answer the card says that instead.
                  if (_requestsFailed && _pendingRequests.isEmpty && _answered == null)
                    _failed("Couldn't load your requests", _retryRequests,
                        busy: _isLoading ? 'Loading your buddy requests' : null)
                  else if (_pendingRequests.isEmpty)
                    _Note(
                      title: _answered ?? 'No pending requests',
                      lines: const ['Search above to add a buddy'],
                    )
                  else
                    ..._pendingRequests.map(_requestCard),
                  // The cards before it end in a gap of 8.
                  SizedBox(height: _pendingRequests.isEmpty ? 24 : 16),
                  if (_recommended.isNotEmpty) ...[
                    Semantics(
                      header: true,
                      child: const Text(
                        'Recommended',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: MidnightColors.text),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ..._recommended.map(_recommendedCard),
                    const SizedBox(height: 16),
                  ],
                  _inviteCard(context),
                ],
              ],
            ),
    );
  }

  Widget _failed(String title, VoidCallback retry, {String? busy}) => _Note(
        title: title,
        lines: const ['Check your internet and try again.'],
        action: busy != null
            ? SizedBox(height: 48, child: Center(child: _Busy(busy)))
            : FilledButton(
                style: midnightButton(fill: MidnightColors.text, ink: SceneColors.onButton),
                onPressed: retry,
                child: const Text('Try again', textAlign: TextAlign.center),
              ),
      );

  /// 56 high, more only for large text.
  Widget _searchField() {
    const none = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(28)),
      borderSide: BorderSide.none,
      gapPadding: 0, // it would add to the 20 at the end
    );
    final empty = _searchController.text.isEmpty;
    return Semantics(
      // The hint is read out only while the field is empty.
      label: empty ? null : 'Search by username',
      child: TextField(
        controller: _searchController,
        cursorColor: MidnightColors.text,
        style: const TextStyle(fontSize: 16, height: 24 / 16, color: MidnightColors.text),
        decoration: InputDecoration(
          hintText: 'Search by username...',
          hintMaxLines: 1,
          hintStyle: const TextStyle(
              fontSize: 16, height: 24 / 16, color: MidnightColors.muted, overflow: TextOverflow.ellipsis),
          filled: true,
          fillColor: MidnightColors.card,
          border: none,
          enabledBorder: none,
          focusedBorder: none,
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(0, 16, 20, 16),
          prefixIcon: const Padding(
            // 12 to the text: Material adds 4 itself.
            padding: EdgeInsets.only(left: 20, right: 8),
            child: Icon(Icons.search, size: 24, color: MidnightColors.muted),
          ),
          prefixIconConstraints: const BoxConstraints(minHeight: 56),
          suffixIcon: empty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close, size: 20, color: MidnightColors.muted),
                  onPressed: _clearSearch,
                ),
          suffixIconConstraints: const BoxConstraints.tightFor(width: 56, height: 56),
        ),
        onChanged: _typed,
      ),
    );
  }

  Widget _requestsHeader(BuildContext context) {
    final c = AppColors.of(context);
    final n = _pendingRequests.length;
    return Semantics(
      container: true,
      header: true,
      label: n == 0 ? 'Buddy requests' : 'Buddy requests, $n waiting',
      excludeSemantics: true,
      child: Row(children: [
        const Flexible(
          child: Text(
            'Buddy requests',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: MidnightColors.text),
          ),
        ),
        if (n > 0) ...[
          const SizedBox(width: 8),
          Container(
            key: const ValueKey('requestCount'),
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            padding: const EdgeInsets.all(4),
            decoration: ShapeDecoration(color: c.streakOrange, shape: const StadiumBorder()),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                '$n',
                style: const TextStyle(
                    fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w800, color: SceneColors.onButton),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _requestCard(Map<String, dynamic> request) {
    final profile = request['user_profiles'];
    final name = profile?['display_name'] as String? ?? 'Unknown';
    // One line each beside the other, smaller when the text is very large.
    Widget button(String text, String spoken, {Color? fill, required Color ink, required VoidCallback onTap}) =>
        Expanded(
          child: FilledButton(
            style: midnightButton(fill: fill, ink: ink),
            onPressed: onTap,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, semanticsLabel: spoken)),
          ),
        );
    return _Card(
      gap: 8,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Person(avatarId: profile?['avatar_id'], name: name, lines: const ['Wants to be your gym buddy']),
        const SizedBox(height: 16),
        if (_processingRequestId == request['id'])
          const SizedBox(height: 48, child: Center(child: _Busy('Answering the request')))
        else
          Row(children: [
            button(
              'Accept',
              'Accept the request from $name',
              fill: MidnightColors.accept,
              ink: MidnightColors.onAccept,
              onTap: () => _once.run(() => _acceptRequest(request['id'], name)),
            ),
            const SizedBox(width: 12),
            button(
              'Decline',
              'Decline the request from $name',
              ink: MidnightColors.text,
              onTap: () => _once.run(() => _declineRequest(request['id'], name)),
            ),
          ]),
      ]),
    );
  }

  Widget _searchResultCard(Map<String, dynamic> user) {
    final name = user['display_name'] as String?;
    final person = _Person(
      avatarId: user['avatar_id'],
      name: name ?? 'Unknown',
      lines: [
        '@${user['username'] ?? 'unknown'}',
        user['fitness_level']?.toString().toUpperCase() ?? 'BEGINNER',
      ],
    );
    final button = _addButton(user['id'], name ?? 'them');
    // Large text: the button goes under the name, or no name would be left.
    return _Card(
      gap: 8,
      child: _largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [person, const SizedBox(height: 12), button],
            )
          : Row(children: [Expanded(child: person), const SizedBox(width: 12), button]),
    );
  }

  bool get _largeText => MediaQuery.textScalerOf(context).scale(16) > 24;

  /// Add, then Requested. [width] is the least it takes.
  Widget _addButton(String id, String name, {double width = 96}) {
    if (_sendingRequestTo == id) {
      return SizedBox(width: width, height: 48, child: const Center(child: _Busy('Sending the request')));
    }
    final asked = _requested.contains(id);
    return FilledButton(
      style: midnightButton(
        fill: asked ? MidnightColors.line : MidnightColors.text,
        ink: asked ? MidnightColors.text : SceneColors.onButton,
        minimumSize: Size(width, 48),
      ),
      onPressed: asked ? null : () => _once.run(() => _sendFriendRequest(id, name)),
      child: Text(
        asked ? 'Requested' : 'Add',
        semanticsLabel: asked ? 'Request sent to $name' : 'Add $name',
      ),
    );
  }

  Widget _recommendedCard(Map<String, dynamic> user) {
    final name = user['username'] as String;
    final person = Expanded(
      child: _Person(
        avatarId: user['avatar_id'],
        name: name,
        lines: ['${user['buddies_in_common']} buddies in common'],
      ),
    );
    // Narrower than in the search, so that the X leaves room for the name.
    final button = _addButton(user['id'], name, width: 72);
    final hide = IconButton(
      tooltip: 'Hide $name',
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      icon: const Icon(Icons.close, size: 20, color: MidnightColors.muted),
      onPressed: () => _hide(user),
    );
    return _Card(
      key: ValueKey(user['id']),
      gap: 8,
      end: 4, // the X has its own room around it
      child: _largeText
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [person, hide]),
              const SizedBox(height: 12),
              Padding(padding: const EdgeInsets.only(right: 12), child: button),
            ])
          : Row(children: [person, const SizedBox(width: 12), button, hide]),
    );
  }

  Widget _inviteCard(BuildContext context) {
    final c = AppColors.of(context);
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text(
          'Not on Gym Buddy yet?',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: MidnightColors.text),
        ),
        const SizedBox(height: 4),
        const Text(
          'Send them a link and build a streak together',
          style: TextStyle(fontSize: 14, color: MidnightColors.muted),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => _once.run(widget.onInvite),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: c.streakOrange,
            foregroundColor: SceneColors.onButton,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          child: const Text('Invite a buddy', textAlign: TextAlign.center),
        ),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.child, this.gap = 0, this.end = 16});

  final Widget child;
  final double gap; // below it
  final double end; // inside, on the right

  @override
  Widget build(BuildContext context) => Container(
        margin: EdgeInsets.only(bottom: gap),
        padding: EdgeInsets.fromLTRB(16, 16, end, 16),
        decoration:
            const BoxDecoration(color: MidnightColors.card, borderRadius: BorderRadius.all(Radius.circular(20))),
        child: child,
      );
}

/// Avatar, name and what is said under it, read out as one.
class _Person extends StatelessWidget {
  const _Person({required this.avatarId, required this.name, required this.lines});

  final String? avatarId;
  final String name;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Row(children: [
          ExcludeSemantics(child: MediaQuery.withNoTextScaling(child: UserAvatar(avatarId: avatarId, size: 48))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                name,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: MidnightColors.text),
              ),
              for (final line in lines)
                Text(line, style: const TextStyle(fontSize: 12, height: 16 / 12, color: MidnightColors.muted)),
            ]),
          ),
        ]),
      );
}

/// Nothing to list, said when it appears.
class _Note extends StatelessWidget {
  const _Note({required this.title, required this.lines, this.action});

  final String title;
  final List<String> lines;
  final Widget? action; // under it

  @override
  Widget build(BuildContext context) => _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
          MergeSemantics(
            child: Semantics(
              liveRegion: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: MidnightColors.text),
                ),
                for (final line in lines)
                  Text(line, style: const TextStyle(fontSize: 14, color: MidnightColors.muted)),
              ]),
            ),
          ),
          ?action,
        ]),
      );
}

class _Busy extends StatelessWidget {
  const _Busy(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 2.5, color: MidnightColors.text, semanticsLabel: label),
      );
}
