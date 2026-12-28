import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:material_ui/material_ui.dart';

// What the Text tab says of the estimated place (add-companion-texts task
// 3.21, locate-by-listening task 6.8). Nothing is drawn beside the text and
// the text is not touched: the paragraph the audio is estimated to be in is
// given the label "Audio is about here" for screen readers, as part of its
// semantics, never an announcement, so no focus ever moves and nothing is
// said when the estimate moves.

/// What a screen reader says of the paragraph the audio is estimated to be in
/// (spec "Estimated place for screen readers").
const String readerMarkerLabel = 'Audio is about here';

/// How far below the top of a content of height [height] the estimated place
/// is for the place [fraction] down it: the least [readerPlaceMinLength] (the
/// start of a paragraph), the most the whole content. Where the text scrolls
/// to.
double readerPlaceEnd(double fraction, double height) =>
    readerPlaceMinLength +
    fraction.clamp(0.0, 1.0) * math.max(0, height - readerPlaceMinLength);

/// Gives the paragraph the estimated place is in the label
/// [readerMarkerLabel] for screen readers, and only that paragraph. [child]
/// (the text) is built once and not rebuilt when the place moves.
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
