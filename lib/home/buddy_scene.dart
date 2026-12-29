import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'buddy_houses.dart';
import 'buddy_mock_data.dart';
import 'buddy_painter.dart';
import 'buddy_scene_logic.dart';
import 'buddy_scene_shapes.dart';
import 'buddy_sky.dart';
import 'buddy_stars.dart';
import 'dashboard_clock.dart';
import 'mountain_scene.dart';
import 'scene_colors.dart';

/// Buddies' background: a tent, a house or a star for each buddy, under the sky
/// of the hour (dev/buddies_mountain_spec.md). The sky and the ground are fixed
/// pictures, each painted once in its own RepaintBoundary; only the buddies' own
/// layers follow the check-ins. The sky keeps its own minute clock, as Home's
/// does, so a new hour rebuilds nothing but the scene.
class BuddyScene extends StatefulWidget {
  const BuddyScene({super.key, required this.stage, required this.buddies, this.clock = DateTime.now});

  final BuddyStage stage;

  /// The named ones first. For [BuddyStage.none]: mine alone, the empty one
  /// beside it is drawn by itself.
  final List<SceneBuddy> buddies;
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
  late List<PlaceLight> _from = _to;
  late List<PlaceLight> _to = _lightsOf(widget);

  /// The named five, then the others as far as the scene has places.
  static List<PlaceLight> _lightsOf(BuddyScene s) {
    final all = [for (final b in s.buddies) b.lit];
    final named = math.min(kFrontSlots.length, all.length);
    final others = all.sublist(named);
    return [
      for (final c in all.take(named).followedBy(switch (s.stage) {
        BuddyStage.village => crowdLights(others, HousesPainter.slots.length),
        BuddyStage.stars => crowdLights(others, kStarSlots.length),
        BuddyStage.milkyWay => const [],
        _ => others,
      }))
        (on: c == null ? 0 : 1, colour: c),
    ];
  }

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
    // From whatever is on screen now. A place that was not there starts dark.
    _from = [
      for (var i = 0; i < next.length; i++)
        i < _to.length ? mixLight(_from[i], _to[i], _curve.value) : (on: 0, colour: null),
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
    final stage = widget.stage;
    final stars = stage == BuddyStage.stars || stage == BuddyStage.milkyWay;
    final nameStyle = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    // There is only so much room between a name and the panel; the list has the
    // names at full size.
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final textScaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    // In a village only the named five have a tent.
    final tents = stage == BuddyStage.village ? math.min(kFrontSlots.length, _to.length) : _to.length;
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
                return _layer(BuddySkyPainter(sky, stars: !stars));
              },
            ),
            _layer(BuddyGroundPainter(stage)),
            if (stage == BuddyStage.village)
              _layer(HousesPainter(from: _from.sublist(tents), to: _to.sublist(tents), fade: _curve)),
            _layer(stars
                ? StarsPainter(
                    buddies: widget.buddies,
                    from: _from,
                    to: _to,
                    fade: _curve,
                    nameStyle: nameStyle,
                    textScaler: textScaler,
                    pixelRatio: pixelRatio,
                  )
                : TentsPainter(
                    stage: stage,
                    buddies: widget.buddies.sublist(0, tents),
                    from: _from.sublist(0, tents),
                    to: _to.sublist(0, tents),
                    fade: _curve,
                    nameStyle: nameStyle,
                    textScaler: textScaler,
                    pixelRatio: pixelRatio,
                  )),
          ],
        ),
      ),
    );
  }

  static Widget _layer(CustomPainter painter) =>
      RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: painter));
}

/// Where the tents stand, the named ones first.
@visibleForTesting
List<(double, double, double)> tentSlots(BuddyStage stage, int tents) => switch (stage) {
      BuddyStage.none => kFewSlots[1],
      BuddyStage.few => tents == 0 ? const [] : kFewSlots[tents - 1],
      _ => [...kFrontSlots, for (final i in kCampFill) kCampSlots[i]],
    };

/// What stands still: the ridges, the pines and the hills of a stage, the warm
/// glow, the dust of the Milky Way, and Home's lower hills in front. No tent
/// reaches down to those, so all of it is one picture.
@visibleForTesting
class BuddyGroundPainter extends ScenePainter {
  const BuddyGroundPainter(this.stage);
  final BuddyStage stage;

  @override
  void draw(Canvas canvas, double height) {
    // The band in the sky lies behind the hill, the light of a village on it.
    if (stage == BuddyStage.stars || stage == BuddyStage.milkyWay) {
      canvas
        ..save()
        ..translate(206, 314)
        ..rotate(-23 * math.pi / 180);
      _glow(canvas, Offset.zero, 330, 52, stage == BuddyStage.stars ? .35 : .8);
      canvas.restore();
    }
    if (stage == BuddyStage.milkyWay) {
      for (final (rgb, width, opacity, points) in kMockDust) {
        canvas.drawPoints(
            PointMode.points,
            [for (var i = 0; i < points.length; i += 2) Offset(points[i], points[i + 1])],
            Paint()
              ..color = Color(0xFF000000 | rgb).withValues(alpha: opacity)
              ..strokeCap = StrokeCap.round
              ..strokeWidth = width);
      }
    }
    for (final (shape, colour) in switch (stage) {
      BuddyStage.none || BuddyStage.few => kFewBackdrop,
      BuddyStage.camp => kCampBackdrop,
      BuddyStage.village => kVillageBackdrop,
      BuddyStage.stars => kStarsBackdrop,
      BuddyStage.milkyWay => kHugeBackdrop,
    }) {
      final path = svgPath(shape);
      canvas.drawPath(
        path,
        colour == null
            ? downPaint(path.getBounds(), SceneColors.nearHill, const [0, .5, 1])
            : (Paint()..color = colour),
      );
    }
    if (stage == BuddyStage.village) _glow(canvas, const Offset(206, 396), 250, 70, .7);
    paintLowHills(canvas, height);
  }

  /// The warm glow, an ellipse.
  static void _glow(Canvas canvas, Offset centre, double rx, double ry, double opacity) {
    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..scale(1, ry / rx);
    roundGlow(canvas, Offset.zero, rx, [for (final a in const [.6, .25, 0.0]) SceneColors.sunEdge.withValues(alpha: a)],
        .45, opacity);
    canvas.restore();
  }

  @override
  bool shouldRepaint(BuddyGroundPainter old) => old.stage != stage;
}

/// The tents with their light, and the names under the big ones.
@visibleForTesting
class TentsPainter extends NamedPainter {
  TentsPainter({
    required this.stage,
    required super.buddies,
    required super.from,
    required super.to,
    required super.fade,
    required super.nameStyle,
    required super.textScaler,
    required super.pixelRatio,
  });

  final BuddyStage stage;

  static final _body = svgPath(kTentBody),
      _fold = svgPath(kTentShade),
      _door = svgPath(kTentDoor),
      _poles = svgPath(kTentPoles),
      _guys = svgPath(kTentGuys);

  late final _slots = tentSlots(stage, to.length);
  late final _big = stage == BuddyStage.none ? _slots.length : to.length.clamp(0, kFrontSlots.length);

  @override
  List<Offset> get nameTops =>
      [for (var i = 0; i < _big && i < to.length; i++) Offset(_slots[i].$1, _slots[i].$2 + 10)];

  /// Five tents stand closer together than fewer do.
  @override
  double get nameWidth => to.length < 5 ? 96 : 80;

  @override
  void draw(Canvas canvas, double height) {
    // The far ones first; of each row the lights before the tents, so no light
    // falls on a neighbour.
    for (final row in [
      [for (var i = _big; i < to.length; i++) i]..sort((a, b) => _slots[a].$2.compareTo(_slots[b].$2)),
      [for (var i = 0; i < _big; i++) i],
    ]) {
      for (final i in row) {
        if (i < to.length) atSlot(canvas, _slots[i], () => _light(canvas, lightOf(i)));
      }
      for (final i in row) {
        atSlot(canvas, _slots[i], () => i < to.length ? _tent(canvas, lightOf(i), big: i < _big) : _empty(canvas));
      }
    }
  }

  static void _light(Canvas canvas, PlaceLight light) {
    final colour = light.colour;
    if (colour == null || light.on == 0) return;
    placeGlow(canvas, const Offset(0, -22), 78, light);
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 4), width: 88, height: 10),
        Paint()..color = colour.withValues(alpha: .5 * light.on));
  }

  static Paint _line(Color colour, double width) => Paint()
    ..color = colour
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;

  static void _tent(Canvas canvas, PlaceLight light, {required bool big}) {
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

  @override
  bool shouldRepaint(TentsPainter old) => super.shouldRepaint(old) || old.stage != stage;
}
