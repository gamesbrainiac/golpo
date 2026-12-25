import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:material_ui/material_ui.dart';

// The margin marker (add-companion-texts task 3.21, spec "Margin marker and
// follow indicator"): a small triangle painted in the gutter of the estimated
// block, level with the estimated place. It is a shape and a position, never
// colour alone, and it is not a text style: the text is not touched, and it
// is moved by repainting this one widget (a value listener), never by
// rebuilding the text. It is decorative for screen readers: the paragraph it
// sits beside says "Audio is about here" instead ([ReaderMarkerLabel], task
// TXT-324), and no focus ever moves and nothing is announced when it moves.

/// Key of the painted marker.
const readerMarkerKey = ValueKey('reader-marker');

/// What a screen reader says of the paragraph the audio is estimated to be in
/// (spec "Margin marker and follow indicator").
const String readerMarkerLabel = 'Audio is about here';

/// The marker's size: width across the gutter, height along the text.
const Size readerMarkerSize = Size(10, 14);

/// The least contrast the marker keeps against the margin (spec).
const double readerMarkerMinContrast = 3;

/// The colour of the marker on [styles]: the accent when it keeps
/// [readerMarkerMinContrast] against the page, otherwise the body text colour
/// (which always does).
Color readerMarkerColor(ReaderTextStyles styles, Color accent) {
  if (contrastRatio(accent, styles.background) >= readerMarkerMinContrast) {
    return accent;
  }
  return styles.body.color ?? accent;
}

/// Draws the marker over the row of block [block] of chapter [chapter], when
/// [marker] says it is there. Fills its parent (the row); ignores touches and
/// is outside the semantics tree.
class ReaderMarkerLayer extends StatelessWidget {
  const ReaderMarkerLayer({
    super.key,
    required this.marker,
    required this.chapter,
    required this.block,
    required this.enabled,
    required this.color,
  });

  final ValueListenable<ReaderMarker?> marker;
  final int chapter;
  final int block;

  /// False while the block's chapter is not in memory (a placeholder row).
  final bool enabled;
  final Color color;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ReaderMarker?>(
    valueListenable: marker,
    builder: (context, at, _) {
      if (!enabled ||
          at == null ||
          at.chapter != chapter ||
          at.block != block) {
        return const SizedBox.shrink();
      }
      return ExcludeSemantics(
        child: IgnorePointer(
          child: CustomPaint(
            key: readerMarkerKey,
            size: Size.infinite,
            painter: ReaderMarkerPainter(
              fraction: at.fraction,
              color: color,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
      );
    },
  );
}

/// Gives the paragraph the marker is beside the label [readerMarkerLabel]
/// for screen readers, and only that paragraph. The label is part of the
/// paragraph's semantics, never an announcement, so moving the estimate sends
/// nothing and moves no focus. [child] (the text) is built once and not
/// rebuilt when the marker moves.
class ReaderMarkerLabel extends StatelessWidget {
  const ReaderMarkerLabel({
    super.key,
    required this.marker,
    required this.chapter,
    required this.block,
    required this.enabled,
    required this.child,
  });

  final ValueListenable<ReaderMarker?> marker;
  final int chapter;
  final int block;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ReaderMarker?>(
    valueListenable: marker,
    child: child,
    builder: (context, at, child) {
      final here =
          enabled && at != null && at.chapter == chapter && at.block == block;
      return Semantics(label: here ? readerMarkerLabel : null, child: child);
    },
  );
}

/// Paints the triangle in the start gutter of a row of the given size,
/// pointing at the text (so mirrored for a right-to-left text).
class ReaderMarkerPainter extends CustomPainter {
  const ReaderMarkerPainter({
    required this.fraction,
    required this.color,
    required this.rtl,
  });

  final double fraction;
  final Color color;
  final bool rtl;

  /// The bounds of the mark in a row of [size].
  Rect markRect(Size size) {
    final h = readerMarkerSize.height;
    final w = readerMarkerSize.width;
    final y = (fraction.clamp(0.0, 1.0) * size.height)
        .clamp(h / 2, math.max(h / 2, size.height - h / 2))
        .toDouble();
    final gap = (readerGutterWidth - w) / 2;
    final left = rtl ? size.width - gap - w : gap;
    return Rect.fromLTWH(left, y - h / 2, w, h);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = markRect(size);
    final path = Path();
    if (rtl) {
      path
        ..moveTo(r.right, r.top)
        ..lineTo(r.left, r.center.dy)
        ..lineTo(r.right, r.bottom);
    } else {
      path
        ..moveTo(r.left, r.top)
        ..lineTo(r.right, r.center.dy)
        ..lineTo(r.left, r.bottom);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(ReaderMarkerPainter old) =>
      old.fraction != fraction || old.color != color || old.rtl != rtl;
}
