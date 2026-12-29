import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'mountain_scene.dart';
import 'scene_colors.dart';

/// One buddy on the scene: a tent, a house or a star. [lit] is their ring
/// colour, null while they are not in today. Only the named five show their
/// [name], with a shield beside it when [onBreak].
typedef SceneBuddy = ({String name, Color? lit, bool onBreak});

/// How far a place is lit (0 to 1), and in which colour.
typedef PlaceLight = ({double on, Color? colour});

/// A place that is dark at one end fades in the colour of the other.
PlaceLight mixLight(PlaceLight a, PlaceLight b, double t) => t == 1
    ? b
    : (
        on: a.on + (b.on - a.on) * t,
        colour: Color.lerp(a.colour ?? b.colour, b.colour ?? a.colour, t),
      );

/// The lights of a crowd on at most [places] places: with more, a picture with
/// the same share in and not in, and at least one of each there is. A check-in
/// then lights the next place; no place ever moves.
List<Color?> crowdLights(List<Color?> crowd, int places) {
  if (crowd.length <= places) return crowd;
  final rings = [for (final c in crowd) ?c];
  var lit = (places * rings.length / crowd.length).round();
  if (rings.isNotEmpty && rings.length < crowd.length) lit = lit.clamp(1, places - 1);
  // Each place looks at buddies of its own first, so that most check-ins leave
  // the colours of the other places as they are.
  Color ring(int place) {
    for (var i = place; i < crowd.length; i += places) {
      if (crowd[i] case final c?) return c;
    }
    return rings[place % rings.length];
  }

  return [for (var i = 0; i < places; i++) i < lit ? ring(i) : null];
}

/// The soft light round a lit place, in its ring colour.
void placeGlow(Canvas canvas, Offset centre, double radius, PlaceLight light, [double opacity = 1]) {
  final colour = light.colour;
  if (colour == null) return;
  roundGlow(canvas, centre, radius, [for (final a in const [.75, .3, 0.0]) colour.withValues(alpha: a)], .45,
      light.on * opacity);
}

/// Draws with the origin at a slot's (x, y) and in its scale.
void atSlot(Canvas canvas, (double, double, double) slot, VoidCallback draw) {
  final (x, y, scale) = slot;
  canvas
    ..save()
    ..translate(x, y)
    ..scale(scale);
  draw();
  canvas.restore();
}

/// A layer of the Buddies scene that follows the check-ins: place i fades from
/// [from] to [to] with [fade], and only this layer repaints.
abstract class LitPainter extends ScenePainter {
  LitPainter({required this.from, required this.to, required this.fade}) : super(repaint: fade);

  final List<PlaceLight> from, to;
  final Animation<double> fade;

  PlaceLight lightOf(int i) => mixLight(from[i], to[i], fade.value);

  @override
  bool shouldRepaint(LitPainter old) => !listEquals(old.from, from) || !listEquals(old.to, to);
}

/// A layer with names under its first places.
abstract class NamedPainter extends LitPainter {
  NamedPainter({
    required this.buddies,
    required super.from,
    required super.to,
    required super.fade,
    required this.nameStyle,
    required this.textScaler,
    required this.pixelRatio,
  });

  final List<SceneBuddy> buddies;
  final TextStyle nameStyle;
  final TextScaler textScaler;
  final double pixelRatio;

  /// Where the names go: the middle of each one's top, in scene units.
  List<Offset> get nameTops;

  /// The width of a name with its shield, in scene units.
  double get nameWidth;

  @override
  void paint(Canvas canvas, Size size) {
    super.paint(canvas, size);
    if (size.isEmpty) return;
    final k = size.width / 412;
    final texts = <(TextPainter, Offset)>[];
    for (final (i, at) in nameTops.indexed) {
      final text = nameText(i, k);
      final onBreak = buddies[i].onBreak;
      final left = at.dx * k - (text.width + (onBreak ? _shieldRoom : 0)) / 2;
      final top = at.dy * k;
      texts.add((text, Offset(left, top)));
      if (onBreak) {
        final shield = _shield();
        texts.add((
          shield,
          Offset(left + text.width + _shieldRoom - _shieldSize, top + (text.height - shield.height) / 2),
        ));
      }
    }
    if (texts.isEmpty) return;
    void all() {
      for (final (text, at) in texts) {
        text.paint(canvas, at);
      }
    }

    // The halo of SceneColors.textHalo, but not as text shadows: Impeller keeps
    // the blurred shadow of a single character (the shield, a "…") and draws it
    // again where that character first was. A text shadow's blur is in pixels
    // of the phone, hence [pixelRatio].
    final box = [for (final (text, at) in texts) at & text.size].reduce((a, b) => a.expandToInclude(b)).inflate(16);
    for (final shadow in SceneColors.textHalo) {
      final sigma = shadow.blurSigma / pixelRatio;
      canvas.saveLayer(
          box,
          Paint()
            ..imageFilter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal)
            ..colorFilter = ColorFilter.mode(shadow.color, BlendMode.srcIn));
      all();
      canvas.restore();
    }
    all();
    for (final (text, _) in texts) {
      text.dispose();
    }
  }

  /// The shield of a break: as on the chat row, 12 with 4 before it.
  static const _shieldSize = 12.0, _shieldRoom = _shieldSize + 4;

  static TextPainter _shield() => TextPainter(
        text: TextSpan(
          text: String.fromCharCode(Icons.shield.codePoint),
          style: TextStyle(
            fontFamily: Icons.shield.fontFamily,
            fontSize: _shieldSize,
            height: 1,
            color: nightColors.avatarRing, // the row's, see midnightTheme
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  /// The name at place [i], one line, cut with "…"; the shield is never cut.
  /// [k]: dp to a scene unit.
  @visibleForTesting
  TextPainter nameText(int i, double k) => TextPainter(
        text: TextSpan(
          text: buddies[i].name,
          style: nameStyle.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Color.lerp(SceneColors.nameDark, SceneColors.cream, lightOf(i).on),
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: nameWidth * k - (buddies[i].onBreak ? _shieldRoom : 0));

  @override
  bool shouldRepaint(NamedPainter old) =>
      super.shouldRepaint(old) ||
      !listEquals(old.buddies, buddies) ||
      old.nameStyle != nameStyle ||
      old.textScaler != textScaler ||
      old.pixelRatio != pixelRatio;
}
