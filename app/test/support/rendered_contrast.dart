// Contrast measured from what the widget tree renders: the colour each text
// and icon is painted in, against the colour painted behind it (the nearest
// Material, DecoratedBox or ColoredBox above it, with translucent layers
// composited over the ones beneath).
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart'
    show contrastRatio;
import 'package:material_ui/material_ui.dart';

/// Text must reach this against its background (WCAG AA, the spec).
const double textContrast = 4.5;

/// Non-text parts (icons, the scrubber, the progress track, chips) must reach
/// this against what they sit on (WCAG 1.4.11).
const double nonTextContrast = 3;

/// One thing painted: its [label], colour and the colour behind it.
class Painted {
  const Painted(this.label, this.fg, this.bg, {required this.isText});

  final String label;
  final Color fg;
  final Color bg;
  final bool isText;

  double get ratio => contrastRatio(_over(fg, bg), bg);

  @override
  String toString() => '$label ${ratio.toStringAsFixed(2)}:1';
}

Color _over(Color top, Color under) => Color.alphaBlend(top, under);

/// The colour painted behind [element]: walks up from it and composites
/// translucent layers until an opaque one is found.
Color backgroundBehind(Element element, Color fallback) {
  final layers = <Color>[];
  var found = false;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    Color? color;
    if (widget is Material) {
      color = switch (widget.type) {
        MaterialType.transparency => null,
        MaterialType.canvas => widget.color ?? Theme.of(ancestor).canvasColor,
        _ => widget.color ?? Theme.of(ancestor).cardColor,
      };
    } else if (widget is DecoratedBox) {
      final decoration = widget.decoration;
      if (decoration is BoxDecoration) color = decoration.color;
    } else if (widget is ColoredBox) {
      color = widget.color;
    }
    if (color != null && color.a > 0) {
      layers.add(color);
      if (color.a >= 1) {
        found = true;
        return false;
      }
    }
    return true;
  });
  var result = found ? layers.removeLast() : fallback;
  for (final layer in layers.reversed) {
    result = Color.alphaBlend(layer, result);
  }
  return result;
}

/// Every visible text and icon under [scope] with its colours.
List<Painted> paintedUnder(
  WidgetTester tester,
  Finder scope, {
  required Color fallbackBackground,
}) {
  final result = <Painted>[];
  for (final element
      in find
          .descendant(of: scope, matching: find.byType(RichText))
          .evaluate()) {
    final paragraph = element.renderObject;
    if (paragraph is! RenderParagraph || !paragraph.attached) continue;
    final text = paragraph.text.toPlainText();
    final color = paragraph.text.style?.color;
    if (text.trim().isEmpty || color == null) continue;
    if (!_onScreen(tester, element)) continue;
    result.add(
      Painted(
        '"$text"',
        color,
        backgroundBehind(element, fallbackBackground),
        isText: true,
      ),
    );
  }
  for (final element
      in find.descendant(of: scope, matching: find.byType(Icon)).evaluate()) {
    final icon = element.widget as Icon;
    final color = icon.color ?? IconTheme.of(element).color;
    if (color == null || icon.icon == null) continue;
    if (!_onScreen(tester, element)) continue;
    result.add(
      Painted(
        'icon 0x${icon.icon!.codePoint.toRadixString(16)}',
        color,
        backgroundBehind(element, fallbackBackground),
        isText: false,
      ),
    );
  }
  return result;
}

bool _onScreen(WidgetTester tester, Element element) {
  final box = element.renderObject;
  if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return false;
  var offstage = false;
  element.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Offstage && w.offstage) offstage = true;
    return !offstage;
  });
  return !offstage;
}
