import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';

/// The worst contrast of each text on the page, only under its own letters.
/// Icons are named by their code.
/// What scrolls away under the header or lies behind the [navBar] is left out.
/// [stray]: so many of a text's worst pixels do not count (a small star of the
/// sky that touches one letter).
Future<Map<String, double>> worstContrasts(WidgetTester t, {double navBar = 0, int stray = 0}) async {
  final screen = t.view.physicalSize;
  final top = t.getRect(find.byType(AppHeader)).bottom;
  final texts = <({RenderParagraph on, InlineSpan was, String text, Color color, List<Rect> at, double from})>[];
  for (final e in find.byType(RichText).evaluate()) {
    final p = e.renderObject! as RenderParagraph;
    final inHeader = e.findAncestorWidgetOfExactType<AppHeader>() != null;
    var start = 0;
    p.text.visitChildren((span) {
      final text = span is TextSpan ? span.text ?? '' : '';
      if (text.isEmpty) return true;
      final code = text.runes.first;
      if (code >= 0x1F000 && code < 0xF0000) return true; // an avatar's emoji is a picture
      final boxes = p.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start += text.length));
      texts.add((
        on: p,
        was: p.text,
        text: text.runes.first >= 0xE000 ? 'icon ${text.runes.first.toRadixString(16)}' : text,
        color: span.style?.color ?? p.text.style!.color!,
        at: [for (final b in boxes) MatrixUtils.transformRect(p.getTransformTo(null), b.toRect())],
        from: inHeader ? 0 : top,
      ));
      return true;
    });
  }
  Future<Color Function(int, int)> shot() async {
    final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    final bytes = (await t.runAsync(
        () async => (await layer.toImage(Offset.zero & screen)).toByteData()))!;
    return (x, y) {
      final i = (y * screen.width.toInt() + x) * 4;
      return Color.fromARGB(255, bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
    };
  }

  // The same page without the letters; their shadows stay.
  InlineSpan clear(InlineSpan s) => s is TextSpan
      ? TextSpan(
          text: s.text,
          children: s.children?.map(clear).toList(),
          style: (s.style ?? const TextStyle()).copyWith(color: const Color(0x00000000)))
      : s;
  final full = await shot();
  for (final p in {for (final x in texts) x.on}) {
    p.text = clear(p.text);
  }
  await t.pump();
  final bare = await shot();
  for (final x in texts) {
    x.on.text = x.was;
  }
  await t.pump();

  final ratios = <String, List<double>>{};
  for (final x in texts) {
    for (final box in x.at) {
      final seen = box.intersect(Rect.fromLTRB(0, x.from, screen.width, screen.height - navBar));
      for (var py = seen.top.ceil(); py < seen.bottom; py++) {
        for (var px = seen.left.ceil(); px < seen.right; px++) {
          final a = full(px, py), b = bare(px, py);
          if ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs() < .12) continue;
          (ratios[x.text] ??= []).add(AppColors.contrastRatio(Color.alphaBlend(x.color, b), b));
        }
      }
    }
  }
  return {
    for (final e in ratios.entries)
      if (e.value.length > stray) e.key: (e.value..sort())[stray],
  };
}
