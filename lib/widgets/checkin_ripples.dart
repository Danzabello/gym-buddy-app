import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Ring radii of the check-in sheet's soft ripples: 125 to ~520 in steps of 62.
const List<double> kRippleRadii = [125, 187, 249, 311, 373, 435, 497];

/// The "Soft ripples" background of the check-in sheet: concentric blurred
/// shadow bands around [center] (the progress ring's centre in this box), each
/// with a thin coloured glint beside it.
///
/// The blur is recorded once into two images (black shadow bands, white glint
/// mask) and redrawn as textures, so a frame of breathing costs two image
/// draws, not a re-run of the blur. The glint colour is applied with a colour
/// filter, so the warn to success cross-fade needs no second image.
class CheckInRipples extends StatefulWidget {
  const CheckInRipples({
    super.key,
    required this.center,
    required this.shadow,
    required this.glint,
    required this.breathe,
  });

  /// Ring centre in this widget's coordinates; nothing paints while null.
  final ValueListenable<Offset?> center;

  /// Shadow band colour (black at 24%).
  final Color shadow;

  /// Glint colour, alpha included; none drawn while null. Repaints when it
  /// changes.
  final ValueListenable<Color?> glint;

  /// 0 to 1, drawn as scale 1.0 to 1.05 about [center].
  final Animation<double> breathe;

  @override
  State<CheckInRipples> createState() => _CheckInRipplesState();
}

class _CheckInRipplesState extends State<CheckInRipples> {
  final _cache = _RippleCache();

  @override
  void dispose() {
    _cache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ponytail: capped at 2x; the bands are blurred, so a sharper texture buys
    // nothing visible and would cost ~8 MB more per image at 2.6x.
    final ratio = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _RipplePainter(
            cache: _cache,
            ratio: ratio,
            shadow: widget.shadow,
            center: widget.center,
            glint: widget.glint,
            breathe: widget.breathe,
          ),
        ),
      ),
    );
  }
}

class _RippleCache {
  ui.Image? shadowImage;
  ui.Image? glintImage;
  Object? _key;

  void ensure(Size size, Offset center, double ratio, Color shadow) {
    final key = (size, center, ratio, shadow);
    if (key == _key) return;
    dispose();
    _key = key;
    shadowImage = _record(size, ratio, (c) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 24
        ..color = shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      for (final r in kRippleRadii) {
        c.drawCircle(center, r, p);
      }
    });
    glintImage = _record(size, ratio, (c) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        // A mask: srcIn keeps only its alpha, the colour comes from the filter.
        ..color = shadow.withAlpha(255)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      for (final r in kRippleRadii) {
        c.drawCircle(center, r + 15, p);
      }
    });
  }

  static ui.Image _record(Size size, double ratio, void Function(Canvas) draw) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    draw(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
        (size.width * ratio).ceil(), (size.height * ratio).ceil());
    picture.dispose();
    return image;
  }

  void dispose() {
    shadowImage?.dispose();
    glintImage?.dispose();
    shadowImage = glintImage = null;
    _key = null;
  }
}

class _RipplePainter extends CustomPainter {
  _RipplePainter({
    required this.cache,
    required this.ratio,
    required this.shadow,
    required this.center,
    required this.glint,
    required this.breathe,
  }) : super(repaint: Listenable.merge([center, glint, breathe]));

  final _RippleCache cache;
  final double ratio;
  final Color shadow;
  final ValueListenable<Offset?> center;
  final ValueListenable<Color?> glint;
  final Animation<double> breathe;

  @override
  void paint(Canvas canvas, Size size) {
    final c = center.value;
    if (c == null || size.isEmpty) return;
    cache.ensure(size, c, ratio, shadow);
    final s = 1.0 + 0.05 * breathe.value;
    final dst = Offset.zero & size;
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..scale(s)
      ..translate(-c.dx, -c.dy);
    void draw(ui.Image image, Paint paint) => canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        dst,
        paint);
    draw(cache.shadowImage!, Paint()..filterQuality = FilterQuality.low);
    final tint = glint.value;
    if (tint != null) {
      draw(
          cache.glintImage!,
          Paint()
            ..filterQuality = FilterQuality.low
            ..colorFilter = ColorFilter.mode(tint, BlendMode.srcIn));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RipplePainter old) =>
      old.ratio != ratio || old.shadow != shadow || old.center != center;
}
