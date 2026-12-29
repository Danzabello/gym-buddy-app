import 'package:flutter/material.dart';

import 'scene_colors.dart';

/// Who of the pair on screen is in today: each one's ring colour, or null
/// while they are not. [label] is what a screen reader says, before the number.
typedef SceneLights = ({Color? me, Color? buddy, String? label});

const SceneLights kNoLights = (me: null, buddy: null, label: null);

/// What the lights say to a screen reader. [buddy] is null for a team of one.
String sceneLabel({required bool meIn, String? buddy, required bool buddyIn}) => [
      meIn ? 'You are in.' : 'You are not in yet.',
      if (buddy != null) buddyIn ? '$buddy is in.' : '$buddy is not in yet.',
    ].join(' ');

/// Shapes in the spec's own words (dev/home_mountain_spec.md, viewBox
/// 412 x 915), so the two can be compared.
@visibleForTesting
const kSceneShapes = (
  farRidge:
      'M0 438L34 410L70 366L104 408L134 432L176 468L206 480L240 462L282 424L316 396L346 346L380 394L412 420V640H0Z',
  snowLeft: 'M70 366L56 383L66 390L73 384L82 392L87 387Z',
  snowRight: 'M346 346L333 368L343 376L351 368L361 378L364 371Z',
  leftPeak: 'M70 366L104 408L134 432L176 468L120 462L92 430Z',
  rightPeak: 'M346 346L316 396L282 424L240 462L298 456L330 416Z',
  nearHill: 'M0 480L48 456L96 478L150 500L206 506L262 496L322 470L370 452L412 476V915H0Z',
  lowHill1: 'M0 590L90 556L190 604L300 562L412 600V915H0Z',
  lowHill2: 'M0 700L120 654L240 712L340 668L412 694V915H0Z',
  lowHill3: 'M0 810L100 770L220 822L330 778L412 806V915H0Z',
);

/// The pines, from the approved mockup (the spec only describes them).
const _trees =
    'M2 447L9 467L6 467L13 484L-9 484L-2 467Z'
    'M15 436L22 459L19 459L27 478L2 478L10 459Z'
    'M29 431L36 453L33 453L41 470L17 470L25 453Z'
    'M43 444L47 455L45 455L49 463L38 463L41 455Z'
    'M54 421L61 444L58 444L67 464L41 464L49 444Z'
    'M65 428L73 451L70 451L78 469L53 469L61 451Z'
    'M73 443L78 459L76 459L81 472L64 472L69 459Z'
    'M81 445L86 462L84 462L90 476L71 476L77 462Z'
    'M92 464L95 473L94 473L97 481L87 481L90 473Z'
    'M100 461L104 474L102 474L107 485L93 485L97 474Z'
    'M114 456L120 475L118 475L125 490L104 490L110 475Z'
    'M122 458L128 478L125 478L132 493L111 493L118 478Z'
    'M293 449L300 470L297 470L304 488L281 488L288 470Z'
    'M307 458L311 471L309 471L314 482L299 482L304 471Z'
    'M316 457L320 468L318 468L322 478L310 478L314 468Z'
    'M323 456L327 466L325 466L329 475L318 475L321 466Z'
    'M332 439L338 457L335 457L342 471L322 471L328 457Z'
    'M338 434L344 453L342 453L348 469L327 469L334 453Z'
    'M347 440L352 454L350 454L355 466L339 466L344 454Z'
    'M360 430L366 447L364 447L370 461L351 461L357 447Z'
    'M369 426L375 443L372 443L379 457L360 457L366 443Z'
    'M382 443L385 454L384 454L388 464L375 464L379 454Z'
    'M396 452L400 463L398 463L402 472L390 472L394 463Z'
    'M409 436L417 460L414 460L422 479L396 479L404 460Z';

/// The sky by the phone's clock, and how strong its stars are. When both are in,
/// the dawn covers it, at any hour.
enum SceneSky {
  morning(SceneColors.morningSky, 0),
  afternoon(SceneColors.afternoonSky, 0),
  evening(SceneColors.eveningSky, .45),
  night(SceneColors.nightSky, 1);

  const SceneSky(this.colors, this.stars);
  final List<Color> colors;
  final double stars;

  static SceneSky at(DateTime now) => switch (now.hour) {
        < 6 || >= 21 => night,
        < 12 => morning,
        < 17 => afternoon,
        _ => evening,
      };
}

/// x, y, radius, opacity.
const _stars = [
  (38.0, 150.0, 1.2, .7),
  (318.0, 160.0, 1.4, .8),
  (366.0, 214.0, 1.0, .6),
  (270.0, 206.0, 1.0, .5),
  (246.0, 142.0, 1.0, .5),
  (390.0, 148.0, 1.0, .5),
  (342.0, 284.0, 1.2, .6),
  (296.0, 250.0, 1.0, .4),
  (20.0, 300.0, 1.1, .5),
];

/// An SVG path of absolute M, L, H, V, C, A and Z, all that Home's drawings
/// use. Of an arc, only a small round one (r r 0 0 1 x y).
Path svgPath(String d) {
  final path = Path();
  var x = 0.0, y = 0.0;
  for (final m in RegExp('([MLHVCAZ])([^MLHVCAZ]*)').allMatches(d)) {
    final n = [for (final v in m[2]!.trim().split(' ')) if (v.isNotEmpty) double.parse(v)];
    switch (m[1]!) {
      case 'M':
        path.moveTo(x = n[0], y = n[1]);
      case 'L':
        path.lineTo(x = n[0], y = n[1]);
      case 'H':
        path.lineTo(x = n[0], y);
      case 'V':
        path.lineTo(x, y = n[0]);
      case 'C':
        path.cubicTo(n[0], n[1], n[2], n[3], x = n[4], y = n[5]);
      case 'A':
        path.arcToPoint(Offset(x = n[5], y = n[6]), radius: Radius.circular(n[0]));
      case 'Z':
        path.close();
    }
  }
  return path;
}

/// Home's background: mountains at night under the sky of the hour, with the
/// light of whoever has checked in today. Three fixed pictures (sky, far ridge, everything in front
/// of it), each painted once in its own RepaintBoundary, and between them the
/// layers that fade. The fades change the paint's own alpha, never an Opacity.
class MountainScene extends StatefulWidget {
  const MountainScene({super.key, this.lights = kNoLights, this.sky = SceneSky.night});

  final SceneLights lights;
  final SceneSky sky;

  static const fade = Duration(milliseconds: 900);

  @override
  State<MountainScene> createState() => _MountainSceneState();
}

class _MountainSceneState extends State<MountainScene> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  late Animation<SceneGlow> _glow = AlwaysStoppedAnimation(SceneGlow.of(widget.lights));

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: MountainScene.fade, value: 1);
    _curve = CurvedAnimation(parent: _controller, curve: const Cubic(.22, 1, .36, 1));
  }

  @override
  void didUpdateWidget(MountainScene old) {
    super.didUpdateWidget(old);
    if (widget.lights.me == old.lights.me && widget.lights.buddy == old.lights.buddy) return;
    _glow = _GlowTween(_glow.value, SceneGlow.of(widget.lights)).animate(_curve);
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final painter in [
              SkyPainter(widget.sky),
              BehindRidgePainter(_glow, widget.sky.stars),
              const _FarRidgePainter(),
              PeakLightPainter(_glow),
              const _FrontPainter(),
              LowLightPainter(_glow),
            ])
              RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: painter)),
          ],
        ),
      );
}

/// How strong each light is (0 to 1), and in which colour. A light that is
/// off has no colour of its own: it fades in or out in the other end's.
@immutable
class SceneGlow {
  const SceneGlow({this.me = 0, this.buddy = 0, this.both = 0, this.meColor, this.buddyColor});

  factory SceneGlow.of(SceneLights l) => SceneGlow(
        me: l.me == null ? 0 : 1,
        buddy: l.buddy == null ? 0 : 1,
        both: l.me == null || l.buddy == null ? 0 : 1,
        meColor: l.me,
        buddyColor: l.buddy,
      );

  final double me, buddy, both;
  final Color? meColor, buddyColor;
}

class _GlowTween extends Animatable<SceneGlow> {
  _GlowTween(this.a, this.b);
  final SceneGlow a, b;

  @override
  SceneGlow transform(double t) {
    if (t == 1) return b;
    double mix(double x, double y) => x + (y - x) * t;
    Color? colour(Color? x, Color? y) => Color.lerp(x ?? y, y ?? x, t);
    return SceneGlow(
      me: mix(a.me, b.me),
      buddy: mix(a.buddy, b.buddy),
      both: mix(a.both, b.both),
      meColor: colour(a.meColor, b.meColor),
      buddyColor: colour(a.buddyColor, b.buddyColor),
    );
  }
}

/// Paints in the spec's 412-wide space, scaled to the width from the top. A
/// shorter screen cuts off the bottom.
abstract class ScenePainter extends CustomPainter {
  const ScenePainter({super.repaint});

  /// [height]: how far down the screen reaches, in scene units.
  void draw(Canvas canvas, double height);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final k = size.width / 412;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(k);
    draw(canvas, size.height / k);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ScenePainter old) => false;
}

/// A layer that fades: it repaints itself on each tick, and nothing else does.
abstract class _LightPainter extends ScenePainter {
  const _LightPainter(this.glow) : super(repaint: glow);
  final Animation<SceneGlow> glow;

  @override
  bool shouldRepaint(_LightPainter old) => old.glow != glow;
}

Paint downPaint(Rect box, List<Color> colors, List<double> stops, [double opacity = 1]) => Paint()
  ..color = Colors.black.withValues(alpha: opacity) // only its alpha counts
  ..shader = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
    stops: stops,
  ).createShader(box);

void roundGlow(Canvas canvas, Offset centre, double radius, List<Color> colors, double middle, double opacity) {
  if (opacity <= 0) return;
  final box = Rect.fromCircle(center: centre, radius: radius);
  canvas.drawCircle(
    centre,
    radius,
    Paint()
      ..color = Colors.black.withValues(alpha: opacity)
      ..shader = RadialGradient(colors: colors, stops: [0, middle, 1]).createShader(box),
  );
}

void _ringLight(Canvas canvas, Offset centre, double radius, Color? colour, double opacity) {
  if (colour == null) return;
  roundGlow(canvas, centre, radius, [for (final a in const [.75, .25, 0.0]) colour.withValues(alpha: a)], .45, opacity);
}

const _sky = Rect.fromLTWH(0, 0, 412, 540);

class SkyPainter extends ScenePainter {
  const SkyPainter(this.sky);
  final SceneSky sky;

  @override
  void draw(Canvas canvas, double height) =>
      canvas.drawRect(_sky, downPaint(_sky, sky.colors, const [0, .55, 1]));

  @override
  bool shouldRepaint(SkyPainter old) => old.sky != sky;
}

/// The dawn sky, the stars on it, and the glows that rise behind the ridge.
/// Buddies uses it with no light on, for the stars alone.
class BehindRidgePainter extends _LightPainter {
  const BehindRidgePainter(super.glow, this.stars);

  /// The sky's own; the dawn has them all.
  final double stars;

  @override
  bool shouldRepaint(BehindRidgePainter old) => super.shouldRepaint(old) || old.stars != stars;

  @override
  void draw(Canvas canvas, double height) {
    final g = glow.value;
    if (g.both > 0) {
      canvas.drawRect(_sky, downPaint(_sky, SceneColors.dawnSky, const [0, .56, .84, 1], g.both));
    }
    final strength = stars + (1 - stars) * g.both;
    for (final (x, y, r, opacity) in _stars) {
      canvas.drawCircle(
          Offset(x, y), r, Paint()..color = SceneColors.cream.withValues(alpha: opacity * strength));
    }
    _ringLight(canvas, const Offset(142, 404), 250, g.meColor, g.me);
    _ringLight(canvas, const Offset(270, 404), 250, g.buddyColor, g.buddy);
    roundGlow(
      canvas,
      const Offset(206, 440),
      200,
      [
        SceneColors.sunCore.withValues(alpha: .95),
        SceneColors.sunEdge.withValues(alpha: .5),
        SceneColors.sunEdge.withValues(alpha: 0),
      ],
      .4,
      g.both,
    );
  }
}

class _FarRidgePainter extends ScenePainter {
  const _FarRidgePainter();
  static final _ridge = svgPath(kSceneShapes.farRidge);

  @override
  void draw(Canvas canvas, double height) =>
      canvas.drawPath(_ridge, Paint()..color = SceneColors.farRidge);
}

/// The lit side of each peak.
@visibleForTesting
class PeakLightPainter extends _LightPainter {
  const PeakLightPainter(super.glow);
  static final _left = svgPath(kSceneShapes.leftPeak), _right = svgPath(kSceneShapes.rightPeak);

  @override
  void draw(Canvas canvas, double height) {
    final g = glow.value;
    for (final (side, colour, opacity) in [(_left, g.meColor, g.me), (_right, g.buddyColor, g.buddy)]) {
      if (colour != null && opacity > 0) {
        canvas.drawPath(side, Paint()..color = colour.withValues(alpha: .55 * opacity));
      }
    }
  }
}

/// Snow, pines, mist and the hills.
class _FrontPainter extends ScenePainter {
  const _FrontPainter();
  static final _snow = svgPath(kSceneShapes.snowLeft + kSceneShapes.snowRight);
  static final _pines = svgPath(_trees);
  static final _near = svgPath(kSceneShapes.nearHill);

  @override
  void draw(Canvas canvas, double height) {
    const mist = Rect.fromLTWH(0, 410, 412, 100);
    canvas
      ..drawPath(_snow, Paint()..color = SceneColors.cream.withValues(alpha: .75))
      ..drawPath(_pines, Paint()..color = SceneColors.trees)
      ..drawRect(
        mist,
        downPaint(mist, [for (final a in const [0.0, .2, .04]) SceneColors.mist.withValues(alpha: a)], const [0, .75, 1]),
      )
      ..drawPath(_near, downPaint(_near.getBounds(), SceneColors.nearHill, const [0, .5, 1]));
    paintLowHills(canvas, height);
  }
}

final _lowHills = [
  (svgPath(kSceneShapes.lowHill1), SceneColors.lowHill1),
  (svgPath(kSceneShapes.lowHill2), SceneColors.lowHill2),
  (svgPath(kSceneShapes.lowHill3), SceneColors.lowHill3),
];

/// The three lower hills, and below them the lowest one's colour down to
/// [height], in scene units.
void paintLowHills(Canvas canvas, double height) {
  for (final (hill, colour) in _lowHills) {
    canvas.drawPath(hill, Paint()..color = colour);
  }
  if (height > 914) {
    canvas.drawRect(Rect.fromLTRB(0, 914, 412, height), Paint()..color = SceneColors.lowHill3);
  }
}

/// The two low lights on the hills.
@visibleForTesting
class LowLightPainter extends _LightPainter {
  const LowLightPainter(super.glow);

  @override
  void draw(Canvas canvas, double height) {
    final g = glow.value;
    _ringLight(canvas, const Offset(70, 610), 170, g.meColor, g.me);
    _ringLight(canvas, const Offset(342, 610), 170, g.buddyColor, g.buddy);
  }
}
