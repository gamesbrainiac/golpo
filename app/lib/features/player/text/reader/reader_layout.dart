import 'dart:math' as math;

import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo_core/golpo_core.dart';

// Pure layout rules of the reader (add-companion-texts tasks 2.13 and 2.25):
// how a block's steps become pixels. Kept free of widgets so the rules can be
// tested on their own.

/// The inset of one block from each edge of the column, in logical pixels.
final class ReaderInsets {
  const ReaderInsets(this.start, this.end);

  static const none = ReaderInsets(0, 0);

  final double start;
  final double end;

  @override
  bool operator ==(Object other) =>
      other is ReaderInsets && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'ReaderInsets($start, $end)';
}

/// The margins of [layout] in pixels. [unit] is the pixel size of one inset
/// step (16 at 100 percent, scaled like the reader's text). Together the two
/// never exceed [readerInsetCapFraction] of [columnWidth]; when they would,
/// both shrink in proportion.
ReaderInsets resolveInsets(
  BlockLayout layout, {
  required double unit,
  required double columnWidth,
}) {
  final start = layout.marginStartSteps * unit;
  final end = layout.marginEndSteps * unit;
  final total = start + end;
  final cap = math.max(0.0, columnWidth) * readerInsetCapFraction;
  if (total <= cap || total == 0) return ReaderInsets(start, end);
  final k = cap / total;
  return ReaderInsets(start * k, end * k);
}

/// The first-line indent of [layout] in pixels, never more than a quarter of
/// the column.
double resolveIndent(
  BlockLayout layout, {
  required double unit,
  required double columnWidth,
}) => math.min(layout.indentSteps * unit, math.max(0.0, columnWidth) / 4);

/// The gap above a block: [defaultGap] plus the LARGER of the previous
/// block's spacing after and this block's spacing before (as CSS collapses
/// adjoining margins). [previous] is null for the first block of a chapter,
/// which gets only its own spacing before.
double gapAbove({
  required BlockLayout layout,
  required BlockLayout? previous,
  required double defaultGap,
  required double spacingUnit,
}) {
  if (previous == null) return layout.spacingBeforeSteps * spacingUnit;
  final steps = math.max(previous.spacingAfterSteps, layout.spacingBeforeSteps);
  return defaultGap + steps * spacingUnit;
}

/// Whether [language] (a BCP 47 tag) is written right to left.
bool isRightToLeftLanguage(String? language) {
  if (language == null || language.isEmpty) return false;
  final primary = language.split(RegExp('[-_]')).first.toLowerCase();
  return const {
    'ar',
    'he',
    'iw',
    'fa',
    'ur',
    'ps',
    'sd',
    'ug',
    'yi',
    'dv',
    'ckb',
  }.contains(primary);
}

/// [address] with every control, line-break and direction character replaced
/// by a visible `U+XXXX` escape, so nothing in it can reorder or hide the
/// text around it. The classifier already refuses such addresses; this is the
/// second line of defence for what the sheet draws.
String neutralizeForDisplay(String address) {
  final out = StringBuffer();
  for (final r in address.runes) {
    final unsafe =
        r <= 0x20 ||
        (r >= 0x7F && r <= 0x9F) ||
        r == 0x061C ||
        r == 0x200B ||
        (r >= 0x200C && r <= 0x200F) ||
        (r >= 0x2028 && r <= 0x202E) ||
        (r >= 0x2060 && r <= 0x2069) ||
        r == 0xFEFF;
    if (unsafe) {
      out.write('[U+${r.toRadixString(16).toUpperCase().padLeft(4, '0')}]');
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}
