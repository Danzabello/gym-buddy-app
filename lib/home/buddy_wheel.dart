import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../widgets/ai_disclosure_tag.dart';
import '../widgets/user_avatar.dart';
import 'checkin_ring.dart';
import 'face_flight.dart';
import 'glass_card.dart';
import 'scene_colors.dart';

/// The ring's size and the gaps round it, for a screen [width] wide with
/// [free] dp between the number and the card under the ring. The ring is 200
/// on a width of 376, at most 224. Extra room goes below it; without enough,
/// the gaps shrink first, then the ring down to 160, then the page scrolls.
({double size, double above, double below}) ringLayout(double width, double free) {
  const above = 4.0, below = 24.0;
  final size = (free - above - below).clamp(160.0, (width * 200 / 376).clamp(160.0, 224.0));
  final spare = math.max(0.0, free - above - below - size);
  final up = math.min(8.0, spare);
  return (size: size, above: above + up, below: below + spare - up);
}

/// One place on the wheel with somebody in it.
class WheelBuddy {
  const WheelBuddy({
    required this.streakId,
    required this.name,
    required this.avatarId,
    required this.isCoachMax,
    required this.ring,
    this.onOpen,
  });

  final String streakId;
  final String name;
  final String? avatarId;
  final bool isCoachMax;

  /// For a screen reader, which cannot see the AI tag.
  String get spoken => isCoachMax ? '$name, AI coach' : name;

  /// Who is in, in which colour, clockwise from the top: the buddy's half on
  /// the right comes first, mine on the left last.
  final List<({Color color, bool checkedIn})> ring;

  /// A tap on the face in the ring.
  final VoidCallback? onOpen;
}

/// The endless wheel: the ring with a face in the middle, the buddies before
/// and after at the sides. [plate] and [star] belong to the one in the middle.
/// They lie over the wheel, not in it: both reach past its page, where taps
/// would go to the next buddy.
class BuddyWheel extends StatelessWidget {
  const BuddyWheel({
    super.key,
    required this.controller,
    required this.size,
    required this.buddies,
    required this.coachMaxFace,
    required this.onPageChanged,
    required this.onAddBuddy,
    required this.plate,
    this.star,
    this.flight,
  });

  final PageController controller;

  /// The ring, across.
  final double size;

  /// Null is a free place, "Add a buddy".
  final List<WheelBuddy?> buddies;
  final Widget Function(double size, bool focused) coachMaxFace;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onAddBuddy;
  final Widget plate;
  final Widget? star;

  /// Brings a face from the climb: until it lands its place in the ring is
  /// empty, then the ring, [plate] and [star] come in.
  final FaceFlight? flight;

  static const side = 64.0;

  /// Room over the ring for the star's tap box, and under it for the plate.
  static const over = 4.0, under = 14.0;

  /// The disc in a ring [size] across, and the art on it.
  static double discOf(double size) => size * 196 / 224;
  static double artOf(double size) => size * 164 / 224;

  /// Puts the faces at the sides 12 from the edges.
  static double viewportFraction(double width) => (width / 2 - 12 - side / 2) / width;

  void _goTo(BuildContext context, int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpToPage(page);
    } else {
      controller.animateToPage(page,
          duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  double? get _page =>
      controller.hasClients && controller.position.haveDimensions ? controller.page : null;

  @override
  Widget build(BuildContext context) {
    // Fades out as its buddy leaves the middle, and in with the next one.
    Widget withMiddle(Widget child) => AnimatedBuilder(
          animation: Listenable.merge([controller, flight?.words]),
          builder: (_, child) {
            final page = _page ?? 0;
            final off = (page - page.round()).abs();
            return Opacity(
                opacity: (1 - off * 2).clamp(0.0, 1.0) * (flight?.words.value ?? 1), child: child);
          },
          child: child,
        );

    return SizedBox(
      height: over + size + under,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            top: over,
            bottom: under,
            child: PageView.builder(
              controller: controller,
              clipBehavior: Clip.none, // the ring is wider than a page
              onPageChanged: (page) => onPageChanged(page % buddies.length),
              itemBuilder: (context, page) => AnimatedBuilder(
                animation: Listenable.merge([controller, flight?.inAir]),
                builder: (context, _) {
                  // 0 in the middle, 1 at the side.
                  final d = ((_page ?? controller.initialPage) - page).abs().clamp(0.0, 1.0).toDouble();
                  final buddy = buddies[page % buddies.length];
                  return OverflowBox(
                    // The ring is wider than its page, or on a tablet smaller.
                    minWidth: 0,
                    minHeight: 0,
                    maxWidth: size,
                    child: Opacity(
                      opacity: 1 - 0.25 * d,
                      child: buddy == null
                          ? _FreePlace(size: lerpDouble(size, side, d)!, d: d, onTap: onAddBuddy)
                          : _face(context, buddy, page, d),
                    ),
                  );
                },
              ),
            ),
          ),
          if (star != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                // Its 48 box ends 4 past the ring's corner.
                child: Transform.translate(
                  offset: Offset(size / 2 + 4 - 24, 0),
                  child: withMiddle(star!),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(child: Center(child: withMiddle(plate))),
          ),
        ],
      ),
    );
  }

  Widget _face(BuildContext context, WheelBuddy buddy, int page, double d) {
    final focused = d < 0.5;
    final onTap = focused ? buddy.onOpen : () => _goTo(context, page);
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      onTap: onTap,
      label: !focused
          ? 'Show ${buddy.spoken}'
          : onTap == null
              ? buddy.name
              : 'Open ${buddy.name}, buddy profile',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: lerpDouble(size, side, d),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (flight?.inAir.value != buddy.streakId)
                WheelFace(
                  buddy: buddy,
                  disc: lerpDouble(discOf(size), side, d)!,
                  art: lerpDouble(artOf(size), 52, d)!,
                  coachMaxFace: coachMaxFace,
                  focused: focused,
                ),
              if (focused)
                Opacity(
                  opacity: 1 - d * 2,
                  child: CheckInRing(
                    key: ValueKey('checkin_ring_${buddy.streakId}'),
                    size: lerpDouble(size, side, d)!,
                    segmentColors: [for (final half in buddy.ring) half.color],
                    checkedIn: [for (final half in buddy.ring) half.checkedIn],
                    track: SceneColors.faintLine,
                    reveal: flight?.ring,
                  ),
                ),
              // He sits between real buddies, and has no nameplate here.
              if (buddy.isCoachMax && !focused)
                Positioned(bottom: 0, child: AiCornerBadge(borderColor: SceneColors.disc.last)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A face on its lit disc. It lives while it is [focused].
class WheelFace extends StatelessWidget {
  const WheelFace({
    super.key,
    required this.buddy,
    required this.disc,
    required this.art,
    required this.coachMaxFace,
    this.focused = false,
  });

  final WheelBuddy buddy;
  final double disc;
  final double art;
  final Widget Function(double size, bool focused) coachMaxFace;
  final bool focused;

  @override
  Widget build(BuildContext context) => Container(
        width: disc,
        height: disc,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: SceneColors.disc,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(color: SceneColors.glassShadow, offset: Offset(0, 8), blurRadius: 24),
          ],
        ),
        child: buddy.isCoachMax
            ? coachMaxFace(art, focused)
            : ClipOval(
                child: UserAvatar(
                  avatarId: buddy.avatarId ?? 'avatar_1',
                  size: art,
                  animated: focused,
                ),
              ),
      );
}

/// "Add a buddy": a dashed circle, see-through in the middle. At the side it
/// lies on the snow of the peaks, so there it is dark glass.
class _FreePlace extends StatelessWidget {
  const _FreePlace({required this.size, required this.d, required this.onTap});

  final double size;
  final double d;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: 'Add a buddy',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: CustomPaint(
            painter: const DashedCircle(),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: SceneColors.glass.withValues(alpha: 0.8 * d),
              ),
              child: Icon(Icons.person_add_rounded,
                  size: lerpDouble(48, 24, d), color: SceneColors.cream),
            ),
          ),
        ),
      );
}

/// A dashed cream edge just inside a round place.
class DashedCircle extends CustomPainter {
  const DashedCircle();

  @override
  void paint(Canvas canvas, Size size) => drawDashes(
      canvas, Path()..addOval((Offset.zero & size).deflate(1)),
      color: SceneColors.dashedLine, width: 2);

  @override
  bool shouldRepaint(DashedCircle old) => false;
}
