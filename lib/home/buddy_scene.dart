import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'buddy_scene_logic.dart';
import 'buddy_scene_shapes.dart';
import 'dashboard_clock.dart';
import 'mountain_scene.dart';
import 'scene_colors.dart';

/// One tent. [lit] is its ring colour, null while its owner is not in today.
/// Only a big tent shows its [name], with a shield beside it when [onBreak].
typedef SceneTent = ({String name, Color? lit, bool onBreak});

/// Buddies' background: a tent for each buddy under the sky of the hour
/// (dev/buddies_mountain_spec.md). The sky, the stars and the ground are fixed
/// pictures, each painted once in its own RepaintBoundary; only the tents
/// follow the check-ins. The sky keeps its own minute clock, as Home's does,
/// so a new hour rebuilds nothing but the scene.
class BuddyScene extends StatefulWidget {
  const BuddyScene({super.key, required this.stage, required this.tents, this.clock = DateTime.now});

  final BuddyStage stage;

  /// The named ones first. For [BuddyStage.none]: mine alone, the empty one
  /// beside it is drawn by itself.
  final List<SceneTent> tents;
  final Clock clock;

  @override
  State<BuddyScene> createState() => _BuddySceneState();
}

class _BuddySceneState extends State<BuddyScene> with SingleTickerProviderStateMixin {
  final _minute = ValueNotifier<int>(0);
  late final Timer _timer;
  late final AppLifecycleListener _life;
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  late List<TentLight> _from = _to;
  late List<TentLight> _to = _lightsOf(widget);

  static List<TentLight> _lightsOf(BuddyScene s) =>
      [for (final t in s.tents) (on: t.lit == null ? 0 : 1, colour: t.lit)];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _minute.value++);
    _life = AppLifecycleListener(onResume: () => _minute.value++);
    _controller = AnimationController(vsync: this, duration: MountainScene.fade, value: 1);
    _curve = CurvedAnimation(parent: _controller, curve: const Cubic(.22, 1, .36, 1));
  }

  @override
  void didUpdateWidget(BuddyScene old) {
    super.didUpdateWidget(old);
    final next = _lightsOf(widget);
    if (listEquals(next, _to)) return;
    // From whatever is on screen now. A tent that was not there starts dark.
    _from = [
      for (var i = 0; i < next.length; i++)
        i < _to.length ? mixTentLight(_from[i], _to[i], _curve.value) : (on: 0, colour: null),
    ];
    _to = next;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _life.dispose();
    _curve.dispose();
    _controller.dispose();
    _minute.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final few = widget.stage == BuddyStage.none || widget.stage == BuddyStage.few;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClockPart(
              tick: _minute,
              clock: widget.clock,
              select: SceneSky.at,
              builder: (_, now) {
                final sky = SceneSky.at(now);
                return Stack(fit: StackFit.expand, children: [
                  _layer(SkyPainter(sky)),
                  _layer(BehindRidgePainter(const AlwaysStoppedAnimation(SceneGlow()), sky.stars)),
                ]);
              },
            ),
            // ponytail: the camp stands in for the village and the stars until
            // their own step.
            _layer(BuddyGroundPainter(few ? kFewBackdrop : kCampBackdrop)),
            _layer(TentsPainter(
              stage: widget.stage,
              tents: widget.tents,
              from: _from,
              to: _to,
              fade: _curve,
              nameStyle: Theme.of(context).textTheme.bodyMedium ?? const TextStyle(),
              // There is only so much room between a tent and the panel; the
              // list has the names at full size.
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
            )),
          ],
        ),
      ),
    );
  }

  static Widget _layer(CustomPainter painter) =>
      RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: painter));
}

/// How far a tent is lit (0 to 1), and in which colour.
typedef TentLight = ({double on, Color? colour});

/// A tent that is dark at one end fades in the colour of the other.
@visibleForTesting
TentLight mixTentLight(TentLight a, TentLight b, double t) => t == 1
    ? b
    : (
        on: a.on + (b.on - a.on) * t,
        colour: Color.lerp(a.colour ?? b.colour, b.colour ?? a.colour, t),
      );

/// Where the tents stand, the named ones first.
@visibleForTesting
List<(double, double, double)> tentSlots(BuddyStage stage, int tents) => switch (stage) {
      BuddyStage.none => kFewSlots[1],
      BuddyStage.few => tents == 0 ? const [] : kFewSlots[tents - 1],
      _ => const [...kFrontSlots, ...kCampSlots],
    };

/// The ridges, the pines and the hills of a stage, with Home's lower hills in
/// front. No tent reaches down to those, so they are part of this one picture.
@visibleForTesting
class BuddyGroundPainter extends ScenePainter {
  const BuddyGroundPainter(this.backdrop);
  final List<(String, Color?)> backdrop;

  @override
  void draw(Canvas canvas, double height) {
    for (final (shape, colour) in backdrop) {
      final path = svgPath(shape);
      canvas.drawPath(
        path,
        colour == null
            ? downPaint(path.getBounds(), SceneColors.nearHill, const [0, .5, 1])
            : (Paint()..color = colour),
      );
    }
    paintLowHills(canvas, height);
  }

  @override
  bool shouldRepaint(BuddyGroundPainter old) => old.backdrop != backdrop;
}

/// The tents with their light, and the names under the big ones.
@visibleForTesting
class TentsPainter extends CustomPainter {
  TentsPainter({
    required this.stage,
    required this.tents,
    required this.from,
    required this.to,
    required this.fade,
    required this.nameStyle,
    required this.textScaler,
  }) : super(repaint: fade);

  final BuddyStage stage;
  final List<SceneTent> tents;
  final List<TentLight> from, to;
  final Animation<double> fade;
  final TextStyle nameStyle;
  final TextScaler textScaler;

  static final _body = svgPath(kTentBody),
      _fold = svgPath(kTentShade),
      _door = svgPath(kTentDoor),
      _poles = svgPath(kTentPoles),
      _guys = svgPath(kTentGuys);

  TentLight lightOf(int i) => mixTentLight(from[i], to[i], fade.value);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final k = size.width / 412;
    final slots = tentSlots(stage, to.length);
    final big = stage == BuddyStage.none ? slots.length : to.length.clamp(0, kFrontSlots.length);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(k);
    // The far ones first; of each row the lights before the tents, so no light
    // falls on a neighbour.
    for (final row in [
      [for (var i = big; i < to.length; i++) i],
      [for (var i = 0; i < big; i++) i],
    ]) {
      for (final i in row) {
        if (i < to.length) _at(canvas, slots[i], (c) => _light(c, lightOf(i)));
      }
      for (final i in row) {
        _at(canvas, slots[i], (c) => i < to.length ? _tent(c, lightOf(i), big: i < big) : _empty(c));
      }
    }
    canvas.restore();
    for (var i = 0; i < big && i < tents.length; i++) {
      final (x, y, _) = slots[i];
      final text = nameText(i, k);
      final onBreak = tents[i].onBreak;
      final left = x * k - (text.width + (onBreak ? _shieldRoom : 0)) / 2;
      final top = (y + 10) * k;
      text.paint(canvas, Offset(left, top));
      if (onBreak) {
        final shield = _shield();
        shield
          ..paint(canvas, Offset(left + text.width + _shieldRoom - _shieldSize, top + (text.height - shield.height) / 2))
          ..dispose();
      }
      text.dispose();
    }
  }

  static void _at(Canvas canvas, (double, double, double) slot, void Function(Canvas) draw) {
    final (x, y, scale) = slot;
    canvas
      ..save()
      ..translate(x, y)
      ..scale(scale);
    draw(canvas);
    canvas.restore();
  }

  static void _light(Canvas canvas, TentLight light) {
    final colour = light.colour;
    if (colour == null || light.on == 0) return;
    roundGlow(canvas, const Offset(0, -22), 78,
        [for (final a in const [.75, .3, 0.0]) colour.withValues(alpha: a)], .45, light.on);
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 4), width: 88, height: 10),
        Paint()..color = colour.withValues(alpha: .5 * light.on));
  }

  static Paint _line(Color colour, double width) => Paint()
    ..color = colour
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;

  static void _tent(Canvas canvas, TentLight light, {required bool big}) {
    final body = Color.lerp(SceneColors.tentDark, light.colour, light.on)!;
    if (big) canvas.drawPath(_guys, _line(SceneColors.tentGuys, 1.5));
    canvas
      ..drawPath(_poles, _line(body, 2.5))
      ..drawPath(_body, Paint()..color = body)
      ..drawPath(_fold, Paint()..color = SceneColors.tentFold)
      ..drawPath(
          _door, Paint()..color = Color.lerp(SceneColors.tentDoorDark, SceneColors.tentDoorLit, light.on)!);
  }

  /// The place of a buddy to come: a dashed outline.
  static void _empty(Canvas canvas) {
    canvas.drawPath(_guys, _line(SceneColors.tentGuys, 1.5));
    for (final side in _body.computeMetrics()) {
      for (var d = 0.0; d < side.length; d += 10) {
        canvas.drawPath(side.extractPath(d, d + 5), _line(SceneColors.dashedLine, 2));
      }
    }
  }

  /// The shield of a break: as on the chat row, 12 with 4 before it.
  static const _shieldSize = 12.0, _shieldRoom = _shieldSize + 4;

  TextPainter _shield() => TextPainter(
        text: TextSpan(
          text: String.fromCharCode(Icons.shield.codePoint),
          style: TextStyle(
            fontFamily: Icons.shield.fontFamily,
            fontSize: _shieldSize,
            height: 1,
            color: nightColors.avatarRing, // the row's, see midnightTheme
            shadows: SceneColors.textHalo,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  /// The name under tent [i], one line, cut with "…"; the shield is never cut.
  /// [k]: dp to a scene unit. Five tents stand closer together than fewer do.
  TextPainter nameText(int i, double k) => TextPainter(
        text: TextSpan(
          text: tents[i].name,
          style: nameStyle.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Color.lerp(SceneColors.nameDark, SceneColors.cream, lightOf(i).on),
            shadows: SceneColors.textHalo,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: (to.length < 5 ? 96 : 80) * k - (tents[i].onBreak ? _shieldRoom : 0));

  @override
  bool shouldRepaint(TentsPainter old) =>
      old.stage != stage ||
      !listEquals(old.tents, tents) ||
      !listEquals(old.from, from) ||
      !listEquals(old.to, to) ||
      old.nameStyle != nameStyle ||
      old.textScaler != textScaler;
}
