import 'package:flutter/widgets.dart';

import 'animated_bear.dart';
import 'animated_coach_max.dart';

/// Which face a rig pulls. Each rig maps it to its own mood.
enum AvatarMood { idle, happy, worried }

/// What a caller drives on a head in place of the painter's own clock.
class RigPose {
  const RigPose({this.ear = 0, this.mouth = 0, this.tilt = 0, this.clock = 0});

  /// Ear flap, 0 at rest to 1 fully out.
  final double ear;

  /// Mouth squash, 0 open to 1 squashed (talking).
  final double mouth;

  /// Head tilt in radians, clockwise, about the chin.
  final double tilt;

  /// Seconds, for what the rig still moves by itself (blinks, an antenna).
  final double clock;
}

/// One avatar species as a motion rig, so a scene (the buddy celebration)
/// can pose any animal without knowing which it is. A new species is one
/// rig beside its painter plus one `case` in [rigFor].
abstract class AvatarRig {
  const AvatarRig();

  /// Seconds in one hop.
  double get hopSeconds;

  /// The hop's height at progress [p] (0 to 1 of [hopSeconds]): 0 at rest,
  /// 1 at the top.
  double hop(double p);

  /// The fill behind the head in a frame (illustration colour).
  Color get tint;

  /// The head on a 240 canvas, scaled to the paint size, in [mood] and [pose].
  CustomPainter painter(AvatarMood mood, RigPose pose);
}

/// The rig for an avatar id. Unknown ids, and null, are the bear.
AvatarRig rigFor(String? avatarId) => switch (avatarId) {
  'coach_max' => const CoachMaxRig(),
  _ => const BearRig(),
};
