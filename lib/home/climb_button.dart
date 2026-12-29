import 'package:flutter/material.dart';

import '../widgets/avatars/animated_coach_max.dart';
import '../widgets/user_avatar.dart';
import 'glass_card.dart';
import 'scene_colors.dart';

/// Opens "Your climb" from Home's header: the first two buddies of the wheel,
/// or Coach Max while there are none. Off until the streaks are loaded.
class ClimbButton extends StatelessWidget {
  const ClimbButton({super.key, required this.faces, required this.onTap});

  final List<ClimbFace> faces;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final two = faces.take(2).toList();
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: 'Your climb',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: GlassCard(
          padding: const EdgeInsets.all(8),
          child: FaceStack(two.isEmpty ? const [coachMaxFace] : two, art: 22),
        ),
      ),
    );
  }
}

/// A small face: null as avatar is Coach Max.
typedef ClimbFace = ({String? avatarId, Color ring});

const ClimbFace coachMaxFace = (avatarId: null, ring: SceneColors.coachMax);

/// Faces of 32 in their ring colour, each 12 over the one before.
class FaceStack extends StatelessWidget {
  const FaceStack(this.faces, {super.key, this.art = 20, this.overlap = 12});

  final List<ClimbFace> faces;
  final double art;
  final double overlap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: faces.isEmpty ? 0 : 32 + (faces.length - 1) * (32 - overlap),
        height: 32,
        child: Stack(
          children: [
            for (final (i, face) in faces.indexed)
              Positioned(
                left: i * (32 - overlap),
                child: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: SceneColors.disc.last,
                    border: Border.all(color: face.ring, width: 2),
                  ),
                  child: ClipOval(
                    child: face.avatarId == null
                        ? AnimatedCoachMax(size: art, faceOnly: true, animate: false)
                        : UserAvatar(avatarId: face.avatarId!, size: art, animated: false),
                  ),
                ),
              ),
          ],
        ),
      );
}
