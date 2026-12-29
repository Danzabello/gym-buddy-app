import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/tab_refresh.dart';
import '../widgets/ai_disclosure_tag.dart';
import '../widgets/avatars/animated_coach_max.dart';
import '../widgets/avatars/avatar_rig.dart';
import '../widgets/press_scale.dart';
import 'glass_card.dart';
import 'scene_colors.dart';
import 'workout_box.dart';

/// The right one of Home's two boxes: Coach Max. A tap has him jump out and
/// say the tip in a speech bubble.
class CoachBox extends StatefulWidget {
  const CoachBox({super.key, required this.tip, this.faceOnly = false});

  /// The tip of the moment, read when he is tapped.
  final Map<String, dynamic> Function() tip;

  /// Next to an invite: only his face, with the AI tag on it.
  final bool faceOnly;

  @override
  State<CoachBox> createState() => _CoachBoxState();
}

class _CoachBoxState extends State<CoachBox> {
  bool _out = false;

  Future<void> _open() async {
    if (_out) return;
    final box = context.findRenderObject()! as RenderBox;
    final route = _TipRoute(
      tip: widget.tip(),
      box: box.localToGlobal(Offset.zero) & box.size,
      reduce: MediaQuery.disableAnimationsOf(context),
    );
    setState(() => _out = true);
    Navigator.of(context, rootNavigator: true).push(route);
    await route.completed; // the bubble has shrunk back into the box
    if (mounted) setState(() => _out = false);
  }

  @override
  Widget build(BuildContext context) => Visibility.maintain(
        visible: !_out,
        child: Semantics(
          container: true,
          excludeSemantics: true,
          button: true,
          label: "Coach Max, AI. Hear today's tip",
          onTap: _open,
          child: PressScale(
            onTap: _open,
            child: GlassCard(
              radius: WorkoutBox.radius,
              padding: EdgeInsets.fromLTRB(widget.faceOnly ? 16 : 12, 8, 12, 8),
              child: Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const AnimatedCoachMax(size: _faceSize),
                      if (widget.faceOnly)
                        const Positioned(
                          right: -6,
                          bottom: -2,
                          child: AiCornerBadge(scale: 0.85, borderColor: SceneColors.glass),
                        ),
                    ],
                  ),
                  if (!widget.faceOnly) ...[
                    const SizedBox(width: 8),
                    const Expanded(child: BoxText(small: 'Coach Max · AI', bold: "Today's tip")),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}

const _faceSize = 40.0;
const _maxSize = 136.0;

/// The bubble over the dimmed page. A route, so that whatever waits for a free
/// Home (the check-in sheet, the header's count) waits for it too, and Back
/// closes it. It leaves when anything opens on top of it.
class _TipRoute extends PopupRoute<void> {
  _TipRoute({required this.tip, required this.box, required this.reduce});

  final Map<String, dynamic> tip;

  /// Where his box is on the screen.
  final Rect box;
  final bool reduce;

  @override
  Color get barrierColor => SceneColors.veil;
  @override
  bool get barrierDismissible => false; // the page takes the taps
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration =>
      reduce ? Duration.zero : const Duration(milliseconds: 300);

  /// Gone at once, without shrinking back.
  void leave() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isActive) navigator?.removeRoute(this);
      });

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    if (nextRoute != null) leave();
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> _) =>
      _Tip(route: this, shrink: animation);
}

class _Tip extends StatefulWidget {
  const _Tip({required this.route, required this.shrink});

  final _TipRoute route;

  /// The route's animation: only its way back moves the bubble.
  final Animation<double> shrink;

  @override
  State<_Tip> createState() => _TipState();
}

class _TipState extends State<_Tip> with SingleTickerProviderStateMixin {
  // Seconds from the tap: the jump runs from 0, the box grows from 0.3, the
  // tail follows, then the words one by one while his mouth moves.
  static const _jump = 1.1, _grow = 0.3, _tail = 0.75, _talk = 0.85, _word = 0.09, _fade = 0.25;

  late final _words = (widget.route.tip['tip'] as String).split(' ');
  late final _end = _talk + (_words.length - 1) * _word + _fade;
  late final _t = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_end * 1000).round()),
  );
  Size? _screen;

  double get _s => _t.value * _end;

  /// 0 to 1 over [length] seconds from [from].
  double _part(double from, double length) => ((_s - from) / length).clamp(0.0, 1.0);

  @override
  void initState() {
    super.initState();
    shownTab.addListener(_onTab);
    widget.route.reduce ? _t.value = 1 : _t.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A turned phone: his box is somewhere else now.
    final screen = MediaQuery.sizeOf(context);
    if (_screen != null && _screen != screen) widget.route.leave();
    _screen = screen;
  }

  @override
  void dispose() {
    shownTab.removeListener(_onTab);
    _t.dispose();
    super.dispose();
  }

  void _onTab() {
    if (!isShown(AppTab.dashboard)) widget.route.leave();
  }

  void _close() {
    if (widget.route.isCurrent) Navigator.of(context).pop();
  }

  /// The first tap finishes the animation, the next one closes.
  void _onTap() => _t.isCompleted ? _close() : _t.value = 1;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final box = widget.route.box;
    // The bubble ends 56 above his box. On a small or scrolled page it stays
    // where both it and he fit on the screen.
    final top = safe.top + 8;
    final bottom = math.max(
        top + _Bubble.minHeight, math.min(box.top - 56, screen.height - safe.bottom - _maxSize));
    final face = Rect.fromLTWH(
        box.left + (box.width < 100 ? 16 : 12), box.center.dy - _faceSize / 2, _faceSize, _faceSize);
    final standing = Rect.fromLTWH(16, bottom - 4, _maxSize, _maxSize);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _onTap,
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedBuilder(
          animation: Listenable.merge([_t, widget.shrink]),
          builder: (context, _) {
            final back = widget.shrink.status == AnimationStatus.reverse
                ? Curves.easeInOut.transform(widget.shrink.value)
                : 1.0;
            final grown = const Cubic(.34, 1.3, .64, 1).transform(_part(_grow, .45)) * back;
            final max = Rect.lerp(face, standing,
                const Cubic(.3, 1.3, .6, 1).transform(_part(_grow, .5)) * back)!;
            return Stack(
              children: [
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: screen.height - bottom,
                  child: _Bubble(
                    // His box, seen from the bubble's bottom left corner.
                    box: box.shift(Offset(-24, -bottom)),
                    grown: grown,
                    maxHeight: bottom - top,
                    category: widget.route.tip['category'] as String,
                    words: _words,
                    wordAt: (i) => _part(_talk + i * _word, _fade),
                    onClose: _close,
                  ),
                ),
                Positioned(
                  left: 84,
                  top: bottom - 1,
                  child: Opacity(
                    opacity: _part(_tail, .2) * (back == 1 ? 1 : 0),
                    child: const CustomPaint(size: Size(36, 24), painter: _TailPainter()),
                  ),
                ),
                Positioned.fromRect(
                  rect: max,
                  child: ExcludeSemantics(
                    child: Transform(
                      alignment: const Alignment(0, .8),
                      transform: _hop(_part(0, _jump), max.width),
                      child: _t.isCompleted
                          ? AnimatedCoachMax(size: max.width)
                          : CustomPaint(
                              painter: const CoachMaxRig().painter(
                                AvatarMood.happy,
                                RigPose(clock: _s, mouth: _mouth()),
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Opens and closes about twice a second while he talks. Past 1 it closes
  /// further than the rig's own chatter, which is made for a smaller face.
  double _mouth() => _s < _talk ? 0 : 2.2 * (0.5 - 0.5 * math.cos((_s - _talk) / .56 * 2 * math.pi));

  /// Leans back, crouches, jumps and lands, at [p] 0 to 1 of the jump.
  static Matrix4 _hop(double p, double size) {
    // [at, degrees, width, height, up (part of his size)]
    const keys = [
      (0.0, 0.0, 1.0, 1.0, 0.0),
      (.10, -8.0, 1.0, 1.0, 0.0),
      (.25, 0.0, 1.18, .78, 0.0),
      (.48, 6.0, .9, 1.14, .3),
      (.72, 0.0, 1.16, .82, 0.0),
      (.86, 0.0, .96, 1.05, 0.0),
      (1.0, 0.0, 1.0, 1.0, 0.0),
    ];
    final i = math.max(1, keys.indexWhere((k) => p <= k.$1));
    final (a, b) = (keys[i - 1], keys[i]);
    final u = Curves.easeInOut.transform((p - a.$1) / (b.$1 - a.$1));
    double mix(double x, double y) => x + (y - x) * u;
    return Matrix4.translationValues(0, -mix(a.$5, b.$5) * size, 0)
      ..scaleByDouble(mix(a.$3, b.$3), mix(a.$4, b.$4), 1, 1)
      ..rotateZ(mix(a.$2, b.$2) * math.pi / 180);
  }
}

/// The speech bubble. It is laid out at its full size from the start and
/// drawn, at [grown] 0 to 1, between [box] and that.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.box,
    required this.grown,
    required this.maxHeight,
    required this.category,
    required this.words,
    required this.wordAt,
    required this.onClose,
  });

  final Rect box;
  final double grown;
  final double maxHeight;
  final String category;
  final List<String> words;

  /// How visible a word is, 0 to 1.
  final double Function(int index) wordAt;
  final VoidCallback onClose;

  static const minHeight = 144.0;

  @override
  Widget build(BuildContext context) {
    final shape = _BubbleShape(box, grown);
    return Semantics(
      container: true,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Tip from Coach Max',
      child: CustomPaint(
        painter: _BubblePainter(shape),
        child: ClipRRect(
          clipper: shape,
          child: Opacity(
            opacity: grown.clamp(0.0, 1.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight, maxHeight: maxHeight),
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          constraints: const BoxConstraints(minHeight: 24),
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.only(right: 40),
                          child: Text(
                            'Coach Max · AI · $category',
                            style: const TextStyle(
                                color: SceneColors.softText,
                                fontSize: 12,
                                height: 16 / 12,
                                letterSpacing: 0),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Flexible(
                          child: SingleChildScrollView(
                            child: Text.rich(
                              TextSpan(children: [
                                for (final (i, word) in words.indexed)
                                  TextSpan(
                                    text: i == 0 ? word : ' $word',
                                    style: TextStyle(
                                        color: SceneColors.cream.withValues(alpha: wordAt(i))),
                                  ),
                              ]),
                              semanticsLabel: words.join(' '),
                              style: const TextStyle(
                                  fontSize: 16,
                                  height: 24 / 16,
                                  letterSpacing: 0,
                                  fontWeight: FontWeight.w500),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Semantics(
                      container: true,
                      excludeSemantics: true,
                      button: true,
                      label: 'Close',
                      onTap: onClose,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onClose,
                        child: const SizedBox.square(
                          dimension: 48,
                          child: Icon(Icons.close_rounded, size: 24, color: SceneColors.cream),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bubble's outline on its way from the box to its full size.
class _BubbleShape extends CustomClipper<RRect> {
  const _BubbleShape(this.box, this.grown);

  /// Seen from the bubble's bottom left corner.
  final Rect box;
  final double grown;

  double get corner => 20 + 4 * grown;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
        Rect.lerp(box.shift(Offset(0, size.height)), Offset.zero & size, grown)!,
        Radius.circular(corner),
      );

  @override
  bool shouldReclip(_BubbleShape old) => old.box != box || old.grown != grown;
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter(this.shape);

  final _BubbleShape shape;

  @override
  void paint(Canvas canvas, Size size) {
    final card = shape.getClip(size);
    final corners = BorderRadius.circular(shape.corner);
    final fill = Color.lerp(SceneColors.glass.withValues(alpha: .8), SceneColors.bubble,
        shape.grown.clamp(0.0, 1.0))!;
    canvas
      ..save()
      ..translate(card.left, card.top);
    final area = Size(card.width, card.height);
    GlassShadow(corners).paint(canvas, area);
    canvas.drawRRect(corners.toRRect(Offset.zero & area), Paint()..color = fill);
    GlassEdge(corners).paint(canvas, area);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BubblePainter old) => shape.shouldReclip(old.shape);
}

/// The tail, pointing at him.
class _TailPainter extends CustomPainter {
  const _TailPainter();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
        Path()
          ..lineTo(34, 0)
          ..cubicTo(28, 8, 14, 18, 2, 23)
          ..cubicTo(8, 15, 8, 8, 0, 0),
        Paint()..color = SceneColors.bubble,
      );

  @override
  bool shouldRepaint(_TailPainter old) => false;
}
