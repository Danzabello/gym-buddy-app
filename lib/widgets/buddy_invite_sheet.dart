import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../services/dashboard_refresh.dart';
import '../services/invite_service.dart';
import '../services/team_sync_service.dart';
import '../theme/app_theme.dart';
import 'user_avatar.dart';

typedef InviteCall = Future<InviteAnswer> Function(String code);

/// Home's side of an invite link: at most one page open, and the stored code
/// cleared when it closes (only if it is still that code).
class BuddyInviteOffer {
  BuddyInviteOffer([InviteService? invites]) : _invites = invites ?? InviteService();
  final InviteService _invites;
  bool _busy = false;

  /// Opens [page] for the stored code, if there is one and no page is open.
  /// A link that arrives while the page is open is offered once it closes.
  Future<void> offer(BuildContext context, Widget Function(String code) page) async {
    if (_busy) return;
    _busy = true; // before the first await: a second caller returns above
    String? shown;
    try {
      final code = await _invites.pendingInviteCode();
      if (code != null && context.mounted) {
        shown = code;
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page(code)));
      }
    } finally {
      if (shown != null) await _invites.clearPendingCodeIf(shown);
      _busy = false;
    }
    final next = await _invites.pendingInviteCode();
    if (next != null && next != shown && context.mounted) await offer(context, page);
  }
}

enum _Call { preview, join }

/// The full-screen page for an invite link opened by a finished account
/// (approved mockup, six states). The inviter's name and avatar come from the
/// server, never from the link.
class BuddyInvitePage extends StatefulWidget {
  const BuddyInvitePage({
    super.key,
    required this.code,
    this.myAvatarId,
    this.preview,
    this.join,
    this.sync,
    this.onSayHi,
  });

  final String code;
  final String? myAvatarId;

  /// Defaults to InviteService; tests pass fakes.
  final InviteCall? preview;
  final InviteCall? join;

  /// Run after a join, before the tabs are marked stale. Defaults to
  /// TeamSyncService().syncAllTeamsCheckIns.
  final Future<void> Function()? sync;

  /// Say hi on the done state, with the new buddy's id. Null hides it.
  final void Function(String buddyId)? onSayHi;

  @override
  State<BuddyInvitePage> createState() => _BuddyInvitePageState();
}

class _BuddyInvitePageState extends State<BuddyInvitePage> with TickerProviderStateMixin {
  InviteAnswer? _answer; // null while the preview is out
  InviteAnswer? _who; // the last answer that named the inviter
  bool _adding = false;
  _Call _last = _Call.preview;
  bool _still = false; // Remove animations is on

  // Entrance, success, and one clock (seconds since the page opened) for the
  // doodles and the 2.4 s pulse.
  late final _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000));
  late final _win = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  // ponytail: runs once for an hour, then everything holds still; a repeat
  // would replay the doodles' draw-in.
  late final _clock = AnimationController(vsync: this, duration: const Duration(hours: 1));

  Animation<double> _at(int startMs, int durMs, [Curve curve = Curves.easeOut]) => CurvedAnimation(
      parent: _enter, curve: Interval(startMs / 3000, (startMs + durMs) / 3000, curve: curve));

  late final _ringDraw = _at(0, 500);
  late final _dotsIn = _at(150, 300);
  late final _pop = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.8, end: 1.05), weight: 60),
    TweenSequenceItem(tween: Tween(begin: 1.05, end: 1.0), weight: 40),
  ]).animate(_at(100, 350, Curves.linear));
  late final _popFade = _at(100, 200);
  late final _titleIn = _at(300, 300);
  late final _subIn = _at(380, 300);
  late final _primaryIn = _at(520, 300);
  late final _secondaryIn = _at(580, 300);
  late final _safetyIn = _at(700, 300);
  late final _swap = CurvedAnimation(parent: _win, curve: const Interval(0, 0.55, curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    _run(_Call.preview);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _enter.value = 1;
      _clock.stop();
    } else {
      if (_enter.value == 0) _enter.forward();
      if (!_clock.isAnimating) _clock.forward();
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _win.dispose();
    _clock.dispose();
    super.dispose();
  }

  Future<void> _run(_Call call) async {
    setState(() {
      _last = call;
      if (call == _Call.join) {
        _adding = true;
      } else {
        _answer = null;
      }
    });
    final svc = InviteService();
    final ask = call == _Call.join ? (widget.join ?? svc.joinInvite) : (widget.preview ?? svc.previewInvite);
    final a = await ask(widget.code);
    if (!mounted) return;
    setState(() {
      _adding = false;
      _answer = a;
      if (a.inviterId != null) _who = a;
    });
    if (a.state == InviteSheetState.alreadyBuddies) _win.value = 1; // both halves, no sparkles
    if (a.state == InviteSheetState.done) {
      if (_still) {
        _win.value = 1;
      } else {
        _win.forward(from: 0);
      }
      // Buddies may be the tab right behind this page: no tab switch comes,
      // so it refetches now and again once the sync has run. A failed
      // refetch keeps what it shows (FriendsPage._load); done stays.
      refreshNow({AppTab.friends});
      try {
        await (widget.sync ?? () => TeamSyncService().syncAllTeamsCheckIns())();
      } catch (_) {
        // The pair is made on the server; the tabs read it again anyway.
      }
      markStale({AppTab.dashboard, AppTab.profile});
      refreshNow({AppTab.friends});
    }
  }

  String get _name {
    final n = _who?.name;
    return n == null || n.isEmpty ? 'your buddy' : n;
  }

  String get _nameCap => _name[0].toUpperCase() + _name.substring(1);

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = _adding ? InviteSheetState.invite : _answer?.state;
    final swap = _still ? Duration.zero : const Duration(milliseconds: 320);

    final (String title, String sub) = switch (state) {
      null => ('', ''),
      InviteSheetState.invite => ('$_nameCap invited you', 'A streak needs two. Add them as your buddy and start yours.'),
      InviteSheetState.done => ('You and $_name are buddies', 'Your streak starts when you both check in today.'),
      InviteSheetState.alreadyBuddies => ("You're already buddies", '$_nameCap is on your Buddies tab.'),
      InviteSheetState.linkDead => ('This invite link no longer works', 'Ask whoever sent it for a new link.'),
      InviteSheetState.couldNotAdd => ("Couldn't add right now", 'Check your connection and try again in a moment.'),
    };

    final sayHi = widget.onSayHi;
    final buddyId = _who?.inviterId;
    final (Widget primary, Widget? secondary) = switch (state) {
      null => (_PrimaryButton(label: 'Loading', busy: true, still: _still), _SecondaryButton('Not now', _close, _still)),
      InviteSheetState.invite => (
          _PrimaryButton(
              label: _adding ? 'Adding $_name…' : 'Add buddy',
              busy: _adding,
              still: _still,
              onTap: _adding ? null : () => _run(_Call.join)),
          _SecondaryButton('Not now', _adding ? null : _close, _still),
        ),
      InviteSheetState.done => sayHi != null && buddyId != null
          ? (
              _PrimaryButton(label: 'Say hi', still: _still, onTap: () {
                _close();
                sayHi(buddyId);
              }),
              _SecondaryButton('Done', _close, _still),
            )
          : (_PrimaryButton(label: 'Done', still: _still, onTap: _close), null),
      InviteSheetState.alreadyBuddies ||
      InviteSheetState.linkDead =>
        (_PrimaryButton(label: 'OK', still: _still, onTap: _close), null),
      InviteSheetState.couldNotAdd => (
          _PrimaryButton(label: 'Try again', still: _still, onTap: () => _run(_last)),
          _SecondaryButton('Not now', _close, _still),
        ),
    };

    final muted = TextStyle(fontSize: 16, height: 1.4, color: c.subtleText);
    final words = KeyedSubtree(
      key: ValueKey('$state $title'),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _Rise(_titleIn, 12, Semantics(
          header: true,
          liveRegion: true,
          child: Text(title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w900, color: scheme.onSurface)),
        )),
        const SizedBox(height: 12),
        _Rise(_subIn, 12, ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Text(sub, textAlign: TextAlign.center, style: muted),
        )),
      ]),
    );

    final buttons = KeyedSubtree(
      key: ValueKey(state == null ? 'loading' : state.name),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (state == InviteSheetState.invite)
          FadeTransition(
            opacity: _safetyIn,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Only add people you know.', style: TextStyle(fontSize: 12, color: c.subtleText)),
            ),
          ),
        _Rise(_primaryIn, 16, primary),
        if (secondary != null) ...[const SizedBox(height: 8), _Rise(_secondaryIn, 16, secondary)],
      ]),
    );

    return PopScope(
      canPop: !_adding,
      child: Scaffold(
        body: Stack(children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DoodlePainter(
                    clock: _clock,
                    still: _still,
                    inks: [scheme.onSurface, c.subtleText, c.avatarRing],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 96, 24, 16),
                      child: Column(children: [
                        _ring(c, state),
                        const SizedBox(height: 32),
                        _Switch(duration: swap, child: words),
                        const Spacer(),
                        const SizedBox(height: 24),
                        _Switch(duration: swap, child: buttons),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _ring(AppColors c, InviteSheetState? state) {
    final who = state == InviteSheetState.linkDead ? null : _who; // that state names no one
    final waiting = state == null || state == InviteSheetState.invite || state == InviteSheetState.couldNotAdd;
    final label = switch (state) {
      InviteSheetState.done || InviteSheetState.alreadyBuddies => 'You and $_name, both halves of the ring',
      _ when who != null => "$_nameCap's half of the ring is ready, yours is waiting",
      _ => 'Invite ring',
    };
    Widget avatar(String? id, String? name, Color ring) => Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            color: c.claySurface,
            shape: BoxShape.circle,
            border: Border.all(color: ring, width: 4),
          ),
          child: ClipOval(child: UserAvatar(avatarId: id, name: name, size: 104, bare: true, semanticLabel: '')),
        );
    final Widget centre = who != null
        ? avatar(who.avatarId, who.name, c.coral)
        : state == InviteSheetState.linkDead
            ? Icon(Icons.link_off_rounded, size: 48, color: c.subtleText)
            : state == InviteSheetState.couldNotAdd
                ? Icon(Icons.cloud_off_rounded, size: 48, color: c.subtleText)
                : const SizedBox.shrink();
    return Semantics(
      label: label,
      container: true,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: 200,
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _RingPainter(
                  draw: _ringDraw,
                  dots: _dotsIn,
                  win: _win,
                  clock: _clock,
                  pulse: waiting && !_still,
                  coral: c.coral,
                  emerald: c.avatarRing,
                  gold: c.warn,
                ),
              ),
            ),
            // Yours grows in on the right on success.
            AnimatedBuilder(
              animation: _swap,
              builder: (_, child) => _swap.value == 0
                  ? const SizedBox.shrink()
                  : Opacity(
                      opacity: _swap.value,
                      child: Transform.translate(
                        offset: Offset(36 * _swap.value, 0),
                        child: Transform.scale(scale: 0.55 * _swap.value, child: child),
                      ),
                    ),
              child: avatar(widget.myAvatarId, null, c.avatarRing),
            ),
            // The inviter's: pops in, then slides left and shrinks on success.
            AnimatedBuilder(
              animation: Listenable.merge([_pop, _swap]),
              builder: (_, child) => Opacity(
                opacity: _popFade.value,
                child: Transform.translate(
                  offset: Offset(-36 * _swap.value, 0),
                  child: Transform.scale(scale: _pop.value * (1 - 0.45 * _swap.value), child: child),
                ),
              ),
              child: centre,
            ),
          ]),
        ),
      ),
    );
  }
}

/// Fades in and rises [dy] px as [t] runs.
class _Rise extends StatelessWidget {
  const _Rise(this.t, this.dy, this.child);
  final Animation<double> t;
  final double dy;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: t,
        child: AnimatedBuilder(
          animation: t,
          builder: (_, child) => Transform.translate(offset: Offset(0, dy * (1 - t.value)), child: child),
          child: child,
        ),
      );
}

/// A state change: the old copy fades out, the new one rises in.
class _Switch extends StatelessWidget {
  const _Switch({required this.duration, required this.child});
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: duration,
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeOut,
        transitionBuilder: (child, t) => _Rise(t, 12, child),
        child: child,
      );
}

/// Scales to .97 while a finger is down (no gesture arena, so the button
/// keeps its own tap and semantics).
class _Press extends StatefulWidget {
  const _Press({required this.enabled, required this.still, required this.child});
  final bool enabled;
  final bool still;
  final Widget child;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v && widget.enabled && !widget.still) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.still, this.onTap, this.busy = false});
  final String label;
  final bool still;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ink = Theme.of(context).scaffoldBackgroundColor; // #0B1F1A on Emerald Ink
    return _Press(
      enabled: onTap != null,
      still: still,
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: c.streakOrange,
            foregroundColor: ink,
            disabledBackgroundColor: c.subtleText.withValues(alpha: 0.24),
            disabledForegroundColor: c.subtleText,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          child: busy
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: c.subtleText),
                  ),
                  if (label != 'Loading') ...[const SizedBox(width: 12), Flexible(child: Text(label, overflow: TextOverflow.ellipsis))],
                ])
              : Text(label),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton(this.label, this.onTap, this.still);
  final String label;
  final VoidCallback? onTap;
  final bool still;

  @override
  Widget build(BuildContext context) => _Press(
        enabled: onTap != null,
        still: still,
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            child: Text(label),
          ),
        ),
      );
}

// ── The ring ───────────────────────────────────────────────────────────────

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.draw,
    required this.dots,
    required this.win,
    required this.clock,
    required this.pulse,
    required Color coral,
    required this.emerald,
    required Color gold,
  })  : _coral = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..color = coral.withValues(alpha: 0.4),
        _solid = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..color = emerald,
        _dot = Paint(),
        _gold = Paint()..color = gold,
        super(repaint: Listenable.merge([draw, dots, win, clock]));

  final Animation<double> draw, dots, win, clock;
  final bool pulse;
  final Color emerald;
  final Paint _coral, _solid, _dot, _gold;

  static const _gap = 0.2; // radians left open at top and bottom: the ring never closes
  static const _half = math.pi - 2 * _gap;
  static final _star = Path()
    ..moveTo(0, -1)
    ..quadraticBezierTo(0.15, -0.15, 1, 0)
    ..quadraticBezierTo(0.15, 0.15, 0, 1)
    ..quadraticBezierTo(-0.15, 0.15, -1, 0)
    ..quadraticBezierTo(-0.15, -0.15, 0, -1)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 7;
    final rect = Rect.fromCircle(center: o, radius: r);

    // The inviter's half: from the top, round the left.
    canvas.drawArc(rect, -math.pi / 2 - _gap, -_half * draw.value, false, _coral);

    // Yours: dotted while waiting, drawn solid on success.
    final w = Curves.easeOut.transform((win.value / 0.55).clamp(0.0, 1.0));
    final breathe = pulse ? 0.725 + 0.275 * math.cos(2 * math.pi * clock.value * 3600 / 2.4) : 1.0; // 1 .. .45, 2.4 s
    final a = dots.value * breathe * (1 - w);
    if (a > 0) {
      _dot.color = emerald.withValues(alpha: a);
      const n = 9;
      for (var i = 0; i < n; i++) {
        final t = -math.pi / 2 + _gap + _half * i / (n - 1);
        canvas.drawCircle(o + Offset(math.cos(t), math.sin(t)) * r, 3.5, _dot);
      }
    }
    if (w > 0) canvas.drawArc(rect, -math.pi / 2 + _gap, _half * w, false, _solid);

    // Four gold sparkles, about 0.8 s.
    for (var i = 0; i < 4; i++) {
      final t = ((win.value - 0.11 - i * 0.05) / 0.7).clamp(0.0, 1.0);
      if (t == 0 || t == 1) continue;
      final s = 7 * math.sin(math.pi * t);
      final ang = -math.pi / 4 + i * math.pi / 2;
      canvas.save();
      canvas.translate(o.dx + math.cos(ang) * (r + 20), o.dy + math.sin(ang) * (r + 20));
      canvas.scale(s);
      canvas.drawPath(_star, _gold);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.pulse != pulse || old.emerald != emerald;
}

// ── Background doodles ─────────────────────────────────────────────────────

/// One doodle of the approved design: centre in a 390-wide space, y from the
/// top of the page; ink 0 cream (main text), 1 muted, 2 mint (avatarRing);
/// [paths] are SVG path data, drawn as strokes.
typedef InviteDoodle = ({
  double x,
  double y,
  double rot,
  double scale,
  int ink,
  double opacity,
  double delay,
  List<String> paths,
});

@visibleForTesting
const kInviteDoodles = <InviteDoodle>[
  (x: 44, y: 56, rot: 0, scale: 1, ink: 0, opacity: .18, delay: .9, paths: ['M0 -9V9', 'M-9 0H9']),
  (x: 338, y: 50, rot: 12, scale: 1.1, ink: 2, opacity: .28, delay: 1.0,
      paths: ['M0 -14L4 -4.5L14 -4.3L6 2L8.5 12L0 6.5L-8.5 12L-6 2L-14 -4.3L-4 -4.5Z']),
  (x: 44, y: 196, rot: 0, scale: 1.3, ink: 1, opacity: .22, delay: 1.1,
      paths: ['M0 0C6 -6 14 0 8 8C2 14 -8 8 -6 -2C-4 -12 10 -16 16 -6']),
  (x: 338, y: 196, rot: 8, scale: 1, ink: 0, opacity: .20, delay: 1.2, paths: ['M12 0L0 22H10L4 44L22 16H12Z']),
  (x: 34, y: 470, rot: -18, scale: 1.1, ink: 0, opacity: .20, delay: 1.3,
      paths: ['M10 0H50', 'M10 -12V12', 'M4 -8V8', 'M50 -12V12', 'M56 -8V8']),
  (x: 316, y: 468, rot: 6, scale: 1.3, ink: 2, opacity: .30, delay: 1.4,
      paths: ['M0 28C-14 24 -16 8 -6 -4C-6 6 0 8 2 4C4 -4 0 -12 6 -22C12 -8 22 -2 20 12C19 22 10 28 0 28Z']),
  (x: 110, y: 520, rot: -4, scale: 1, ink: 1, opacity: .22, delay: 1.5,
      paths: ['M0 0C8 -10 16 10 24 0S40 -10 48 0S64 10 72 0']),
  (x: 236, y: 586, rot: 0, scale: 1.3, ink: 0, opacity: .18, delay: 1.6,
      paths: ['M0 10C-18 -2 -10 -16 0 -6C10 -16 18 -2 0 10Z']),
  (x: 60, y: 590, rot: -8, scale: 1, ink: 0, opacity: .20, delay: 1.7,
      paths: ['M-8 -4C-8 -16 8 -16 8 -4', 'M-2 -4A13 13 0 1 0 2 -4']),
  (x: 322, y: 606, rot: 0, scale: 1, ink: 1, opacity: .20, delay: 1.8,
      paths: ['M-8 0A8 8 0 1 0 8 0A8 8 0 1 0 -8 0']),
  (x: 188, y: 462, rot: 0, scale: .8, ink: 2, opacity: .30, delay: 1.9, paths: ['M0 -9V9', 'M-9 0H9']),
  (x: 150, y: 626, rot: 20, scale: 1, ink: 2, opacity: .22, delay: 2.0, paths: ['M0 0L8 8L22 -8']),
];

/// The absolute SVG path commands the doodles use: M L H V C S A Z.
@visibleForTesting
Path parseSvgPath(String d) {
  final tokens = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)').allMatches(d).map((m) => m[0]!).toList();
  final path = Path();
  var i = 0;
  String? cmd;
  var cur = Offset.zero, start = Offset.zero;
  Offset? ctrl; // the last cubic's second control point, for S
  double n() => double.parse(tokens[i++]);
  Offset pt() => Offset(n(), n());
  while (i < tokens.length) {
    if (RegExp(r'^[A-Za-z]$').hasMatch(tokens[i])) cmd = tokens[i++];
    final was = cmd;
    switch (cmd) {
      case 'M':
        cur = start = pt();
        path.moveTo(cur.dx, cur.dy);
        cmd = 'L'; // more pairs after M are lines
      case 'L':
        cur = pt();
        path.lineTo(cur.dx, cur.dy);
      case 'H':
        cur = Offset(n(), cur.dy);
        path.lineTo(cur.dx, cur.dy);
      case 'V':
        cur = Offset(cur.dx, n());
        path.lineTo(cur.dx, cur.dy);
      case 'C' || 'S':
        final c1 = cmd == 'C' ? pt() : (ctrl == null ? cur : cur * 2 - ctrl);
        final c2 = pt();
        cur = pt();
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, cur.dx, cur.dy);
        ctrl = c2;
      case 'A':
        final r = Radius.elliptical(n(), n());
        final rot = n();
        final large = n() != 0, sweep = n() != 0;
        cur = pt();
        path.arcToPoint(cur, radius: r, rotation: rot, largeArc: large, clockwise: sweep);
      case 'Z':
        path.close();
        cur = start;
        cmd = null; // a number after Z is an error
      default:
        throw FormatException('unsupported path data at token $i', d);
    }
    if (was != 'C' && was != 'S') ctrl = null;
  }
  return path;
}

class _DoodlePainter extends CustomPainter {
  _DoodlePainter({required this.clock, required this.still, required List<Color> inks})
      : _inks = [for (final d in kInviteDoodles) inks[d.ink].withValues(alpha: d.opacity)],
        super(repaint: clock);

  final Animation<double> clock; // seconds since the page opened, / 3600
  final bool still;
  final List<Color> _inks;
  final _pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static const _steps = 30; // draw-in frames, cut once so painting allocates nothing
  static final _paths = [
    for (final d in kInviteDoodles) [for (final s in d.paths) parseSvgPath(s)],
  ];
  static final _cuts = [
    for (final ps in _paths) [for (final p in ps) _cutsOf(p)],
  ];

  static List<Path> _cutsOf(Path p) {
    final ms = p.computeMetrics().toList();
    final total = ms.fold<double>(0, (a, m) => a + m.length);
    return [
      for (var k = 1; k < _steps; k++) _prefix(ms, total * k / _steps),
    ];
  }

  static Path _prefix(List<ui.PathMetric> ms, double len) {
    final out = Path();
    for (final m in ms) {
      if (len <= 0) break;
      out.addPath(m.extractPath(0, math.min(len, m.length)), Offset.zero);
      len -= m.length;
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final sec = still ? double.infinity : clock.value * 3600;
    final sx = size.width / 390;
    for (var i = 0; i < kInviteDoodles.length; i++) {
      final d = kInviteDoodles[i];
      final t = ((sec - d.delay) / 0.9).clamp(0.0, 1.0);
      if (t == 0) continue;
      final drawn = Curves.easeOut.transform(t);
      // Float: 5 s ease-in-out legs, back and forth, from delay + 1.2 s.
      final f = (sec - d.delay - 1.2) / 5;
      var v = 0.0;
      if (f > 0 && f.isFinite) {
        final leg = f.floor();
        v = Curves.easeInOut.transform(leg.isEven ? f - leg : 1 - (f - leg));
      }
      _pen.color = _inks[i];
      canvas.save();
      canvas.translate(d.x * sx, d.y - 6 * v);
      canvas.rotate((d.rot + 4 * v) * math.pi / 180);
      canvas.scale(d.scale);
      for (var j = 0; j < d.paths.length; j++) {
        if (drawn >= 1) {
          canvas.drawPath(_paths[i][j], _pen);
        } else {
          final k = (drawn * _steps).floor();
          if (k > 0) canvas.drawPath(_cuts[i][j][k - 1], _pen);
        }
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DoodlePainter old) => old.still != still || !listEquals(old._inks, _inks);
}
