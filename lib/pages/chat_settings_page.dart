import 'package:flutter/material.dart';

import '../services/chat_service.dart';
import '../services/friend_service.dart';
import '../theme/app_theme.dart';
import '../widgets/chat_options.dart' show chatMutedLine;
import '../widgets/status_toast.dart';
import '../widgets/user_avatar.dart';
import 'help_support_page.dart' show openPrivacyPolicy;

/// Settings → Chat (board 20): muted buddies, blocked people, what is coming.
class ChatSettingsPage extends StatefulWidget {
  const ChatSettingsPage({super.key, @visibleForTesting this.openPolicy = openPrivacyPolicy});

  final Future<bool> Function() openPolicy;

  @override
  State<ChatSettingsPage> createState() => _ChatSettingsPageState();
}

class _ChatSettingsPageState extends State<ChatSettingsPage> {
  ChatService get _chat => ChatService.session;

  /// Null until the first load answers. Rows are user_profiles fields.
  List<Map<String, dynamic>>? _muted, _blocked;
  Map<String, DateTime?> _until = {};
  bool _failed = false;
  int _loadId = 0; // only the newest load may change what is shown
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// A failed reload keeps what is shown.
  Future<void> _load() async {
    final id = ++_loadId;
    try {
      final (until, blocked, buddies) = await (
        _chat.loadMutes(),
        _chat.loadBlocked(),
        FriendService().getFriends(strict: true),
      ).wait;
      if (!mounted || id != _loadId) return;
      setState(() {
        _failed = false;
        _until = until;
        // A mute outlives the buddy on the server; only buddies are listed.
        _muted = _byName([
          for (final b in buddies)
            if (until.containsKey(b['id'])) b,
        ]);
        _blocked = _byName([...blocked]);
      });
    } catch (_) {
      if (mounted && id == _loadId) setState(() => _failed = true);
    }
  }

  static String _name(Map<String, dynamic> p) => p['display_name'] as String? ?? 'Buddy';

  static List<Map<String, dynamic>> _byName(List<Map<String, dynamic>> l) =>
      l..sort((a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase()));

  /// Unmute or unblock, then reload. What counts is whether the row is still
  /// there: [ChatService.unblock] says false for "nothing to remove" too.
  Future<void> _act(
    String id,
    Future<bool> Function() call,
    List<Map<String, dynamic>>? Function() rows,
    String failed,
  ) async {
    if (!_busy.add(id)) return;
    setState(() {});
    if (await call() && mounted) setState(() => rows()?.removeWhere((r) => r['id'] == id));
    if (!mounted) return;
    // Offline, the client retries a read for several seconds: answer sooner, the
    // late load still lands.
    await _load().timeout(const Duration(seconds: 3), onTimeout: () {});
    if (!mounted) return;
    setState(() => _busy.remove(id));
    if (rows()?.any((r) => r['id'] == id) ?? false) showClayToast(context, StatusKind.danger, failed);
  }

  Future<void> _openPolicy() async {
    var ok = false;
    try {
      ok = await widget.openPolicy();
    } catch (_) {}
    if (!ok && mounted) showClayToast(context, StatusKind.danger, "Couldn't open the privacy policy.");
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Profile · Settings', style: TextStyle(fontSize: 12, color: c.subtleText)),
            Text(
              'Chat',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: cs.onSurface),
            ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: c.sectionBackground, borderRadius: BorderRadius.circular(14)),
              child: Text(
                "Only your buddies can message you. Messages disappear 24 h after they're sent. "
                "Your buddy sees when you've read their message.",
                style: TextStyle(fontSize: 13, height: 1.4, color: c.subtleText),
              ),
            ),
            ..._lists(c, cs),
            _label('COMING LATER', c),
            _readReceipts(c, cs),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: cs.primary,
                  minimumSize: const Size(44, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  textStyle: const TextStyle(fontSize: 14, decoration: TextDecoration.underline),
                ),
                onPressed: _openPolicy,
                child: const Text('How chat data is handled (Privacy policy)'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _lists(AppColors c, ColorScheme cs) {
    final muted = _muted, blocked = _blocked;
    if (muted == null || blocked == null) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: !_failed
                ? CircularProgressIndicator(color: c.subtleText)
                : Column(
                    children: [
                      Text(
                        "Couldn't load your chat settings.",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: c.subtleText),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: cs.onSurface, minimumSize: const Size(48, 48)),
                        onPressed: () {
                          setState(() => _failed = false);
                          _load();
                        },
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
          ),
        ),
      ];
    }
    final now = _chat.serverNow();
    return [
      if (muted.isEmpty && blocked.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'Nothing muted or blocked.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: c.subtleText),
          ),
        ),
      if (muted.isNotEmpty) _label('MUTED', c),
      for (final p in muted)
        _person(p, chatMutedLine(_until[p['id']], now), 'Unmute', c, cs, () {
          final id = p['id'] as String;
          _act(id, () => _chat.unmute(id), () => _muted, "Couldn't unmute ${_name(p)}. Please try again.");
        }),
      if (blocked.isNotEmpty) _label('BLOCKED', c),
      for (final p in blocked)
        _person(p, "Unblocking won't restore the buddy or streak", 'Unblock', c, cs, () {
          final id = p['id'] as String;
          _act(id, () => _chat.unblock(id), () => _blocked, "Couldn't unblock ${_name(p)}. Please try again.");
        }),
    ];
  }

  Widget _label(String text, AppColors c) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(fontSize: 13, letterSpacing: 0.8, fontWeight: FontWeight.w700, color: c.subtleText),
      ),
    ),
  );

  Widget _person(
    Map<String, dynamic> p,
    String line,
    String action,
    AppColors c,
    ColorScheme cs,
    VoidCallback onPressed,
  ) {
    final name = _name(p);
    final who = MergeSemantics(
      child: Row(
        children: [
          UserAvatar(avatarId: p['avatar_id'] as String?, name: name, size: 40, semanticLabel: ''),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurface),
                ),
                Text(line, style: TextStyle(fontSize: 12, color: c.subtleText)),
              ],
            ),
          ),
        ],
      ),
    );
    final button = OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: cs.onSurface,
        side: BorderSide(color: c.subtleText),
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      onPressed: _busy.contains(p['id']) ? null : onPressed,
      child: Text(action, semanticsLabel: '$action $name'),
    );
    return Container(
      key: ValueKey('$action-${p['id']}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        color: c.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.cardBorder, width: 0.5),
      ),
      // At large text the button goes under the name, or the name has no room.
      child: MediaQuery.textScalerOf(context).scale(1) > 1.4
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [who, const SizedBox(height: 8), button])
          : Row(
              children: [
                Expanded(child: who),
                const SizedBox(width: 10),
                button,
              ],
            ),
    );
  }

  /// Shown, not usable: there is no read-receipt setting yet.
  Widget _readReceipts(AppColors c, ColorScheme cs) => Semantics(
    container: true,
    excludeSemantics: true,
    enabled: false,
    label: 'Read receipts, coming later, not available',
    child: Opacity(
      opacity: 0.5,
      child: CustomPaint(
        painter: _DashedBorder(c.subtleText),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Read receipts',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurface),
                    ),
                    Text(
                      "Turn off and you won't see theirs either",
                      style: TextStyle(fontSize: 12, color: c.subtleText),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const Switch(value: true, onChanged: null),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
