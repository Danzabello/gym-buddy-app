import 'dart:io';

import 'package:flutter/services.dart';

/// The phone's own font, from the Flutter SDK. The default test font is about
/// twice as wide, so what fits or wraps can only be checked with this one.
Future<void> loadRoboto() async {
  final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
    loader.addFont(
        File('$fonts/Roboto-$weight.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
  }
  await loader.load();
}
