import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';

import '../theme/keeper_colors.dart';
import 'buddy_painter.dart';

/// On only in a build made with `--dart-define=BUDDIES_PREVIEW=true`, for the
/// owner's phone check of the scenes nobody has the buddies for yet. Nothing
/// of it is in a normal build, and it never touches the list or the server.
const kBuddiesPreview = bool.fromEnvironment('BUDDIES_PREVIEW');

/// Steps through the real buddies and these numbers of made-up ones.
class BuddiesPreview extends StatefulWidget {
  const BuddiesPreview({super.key, required this.builder});

  /// [madeUp] is null for the real ones. [title] stands in the headline, a tap
  /// on it is [next].
  final Widget Function(BuildContext context, List<SceneBuddy>? madeUp, String title, VoidCallback next) builder;

  static const counts = [null, 16, 50, 51, 500, 1200];

  /// Always the same ones. Of the named five the second is not in yet and the
  /// third is on a break; 7 in 11 of the others are in, as in the mockup.
  static List<SceneBuddy> madeUp(int count) {
    final rings = borderColors.values.toList();
    return [
      for (final (i, name) in const ['Sam', 'Alex', 'Jo', 'Maximiliana Montgomery', 'Kim'].indexed)
        (name: name, lit: i == 1 || i == 2 ? null : rings[i], onBreak: i == 2),
      for (var i = 5; i < count; i++)
        (name: '', lit: i % 11 < 7 ? rings[i % rings.length] : null, onBreak: false),
    ];
  }

  @override
  State<BuddiesPreview> createState() => _BuddiesPreviewState();
}

class _BuddiesPreviewState extends State<BuddiesPreview> {
  var _step = 0;
  List<SceneBuddy>? _madeUp;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addTimingsCallback(_log);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeTimingsCallback(_log);
    super.dispose();
  }

  /// The frame times, for logcat.
  void _log(List<FrameTiming> frames) {
    String of(Duration Function(FrameTiming) part) {
      final ms = [for (final f in frames) part(f).inMicroseconds / 1000]..sort();
      return 'median ${ms[ms.length ~/ 2].toStringAsFixed(1)} max ${ms.last.toStringAsFixed(1)}';
    }

    debugPrint('BuddiesPreview ${BuddiesPreview.counts[_step] ?? 'real'}: ${frames.length} frames, '
        'build ms ${of((f) => f.buildDuration)}, raster ms ${of((f) => f.rasterDuration)}');
  }

  void _next() => setState(() {
        _step = (_step + 1) % BuddiesPreview.counts.length;
        final count = BuddiesPreview.counts[_step];
        _madeUp = count == null ? null : BuddiesPreview.madeUp(count);
      });

  @override
  Widget build(BuildContext context) => widget.builder(
      context, _madeUp, _madeUp == null ? 'Preview: your real buddies' : 'Preview: made-up buddies', _next);
}
