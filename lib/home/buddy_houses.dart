import 'package:flutter/material.dart';

import 'buddy_mock_data.dart';
import 'buddy_painter.dart';
import 'buddy_scene_shapes.dart';
import 'mountain_scene.dart';
import 'scene_colors.dart';

/// The houses of the village behind the five tents, in the order of
/// [kHouseFill], so that they are spread at any number.
class HousesPainter extends LitPainter {
  HousesPainter({required super.from, required super.to, required super.fade});

  static final _walls = svgPath(kHouseWalls), _roof = svgPath(kHouseRoof), _windows = svgPath(kHouseWindows);

  static final slots = [for (final i in kHouseFill) kHouseSlots[i]];

  /// The rows from the back: each has a scale of its own.
  static final _rows = [
    for (final scale in {for (final s in slots) s.$3}.toList()..sort())
      [for (final (i, s) in slots.indexed) if (s.$3 == scale) i],
  ];

  @override
  void draw(Canvas canvas, double height) {
    // Of each row the lights before the houses, so no light falls on a neighbour.
    for (final row in _rows) {
      final here = [for (final i in row) if (i < to.length) i];
      for (final i in here) {
        atSlot(canvas, slots[i], () => placeGlow(canvas, const Offset(0, -8), 26, lightOf(i), .8));
      }
      for (final i in here) {
        final light = lightOf(i);
        Paint mix(Color dark, Color? lit) => Paint()..color = Color.lerp(dark, lit, light.on)!;
        atSlot(canvas, slots[i], () {
          canvas
            ..drawPath(_walls, mix(SceneColors.houseDark, SceneColors.houseLit))
            ..drawPath(_roof, mix(SceneColors.roofDark, light.colour ?? SceneColors.roofDark))
            ..drawPath(_windows, mix(SceneColors.windowDark, SceneColors.tentDoorLit));
        });
      }
    }
  }
}
