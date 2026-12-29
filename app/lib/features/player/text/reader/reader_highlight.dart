import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Where the audio is in the text, marked for a few seconds after play, pause or
// the position button (locate-by-listening tasks 6.10 and 6.11). It is painted behind the words, like a text
// marker: the spans, their layout and their semantics are not touched, so
// nothing re-wraps, moves or is announced, and only the row it is in is
// painted again while it fades.

/// How long the text stays marked, from the moment it is in view.
const Duration readerHighlightTime = Duration(seconds: 3);

/// How long it takes to appear and to go; no time with reduced motion.
const Duration readerHighlightFade = Duration(milliseconds: 200);

/// What to mark: counted word [word] (1-based) of block [block] of text
/// chapter [chapter], with its sentence or its whole paragraph.
final class ReaderHighlightTarget {
  const ReaderHighlightTarget({
    required this.chapter,
    required this.block,
    required this.word,
    required this.sentence,
  });

  final int chapter;
  final int block;

  /// When the block has no such word, all of the block is marked.
  final int word;

  /// The sentence that holds the word; false for its paragraph.
  final bool sentence;
}

/// What is marked: characters [start] to [end] of the block's plain text.
@immutable
final class ReaderHighlight {
  const ReaderHighlight({
    required this.chapter,
    required this.block,
    required this.start,
    required this.end,
  });

  /// The text [target] means in [block].
  factory ReaderHighlight.of(ReaderHighlightTarget target, TextBlock block) {
    final place = placeOfWord(block, target.word);
    final part = place == null
        ? (start: 0, end: block.plainText.length)
        : target.sentence
        ? place.sentence
        : place.paragraph;
    return ReaderHighlight(
      chapter: target.chapter,
      block: target.block,
      start: part.start,
      end: part.end,
    );
  }

  final int chapter;
  final int block;
  final int start;
  final int end;

  @override
  String toString() => 'ReaderHighlight($chapter, $block, $start to $end)';
}

/// The address of the row a [ReaderHighlightText] is in.
final class ReaderRowAddress extends InheritedWidget {
  const ReaderRowAddress({
    super.key,
    required this.chapter,
    required this.block,
    required super.child,
  });

  final int chapter;
  final int block;

  @override
  bool updateShouldNotify(ReaderRowAddress old) =>
      old.chapter != chapter || old.block != block;
}

/// Paints the highlight behind the one paragraph in [child], whose text is
/// that of the block from [start] on, after [leading] characters of its own.
class ReaderHighlightText extends SingleChildRenderObjectWidget {
  const ReaderHighlightText({
    super.key,
    required this.highlight,
    required this.opacity,
    required this.color,
    required this.start,
    this.leading = 0,
    required super.child,
  });

  final ValueListenable<ReaderHighlight?> highlight;
  final Animation<double> opacity;
  final Color color;
  final int start;
  final int leading;

  @override
  RenderReaderHighlight createRenderObject(BuildContext context) {
    final row = context.dependOnInheritedWidgetOfExactType<ReaderRowAddress>();
    return RenderReaderHighlight(
      highlight: highlight,
      opacity: opacity,
      color: color,
      row: row == null ? null : (row.chapter, row.block),
      start: start,
      leading: leading,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderReaderHighlight renderObject,
  ) {
    final row = context.dependOnInheritedWidgetOfExactType<ReaderRowAddress>();
    renderObject.update(
      highlight: highlight,
      opacity: opacity,
      color: color,
      row: row == null ? null : (row.chapter, row.block),
      start: start,
      leading: leading,
    );
  }
}

/// See [ReaderHighlightText].
class RenderReaderHighlight extends RenderProxyBox {
  RenderReaderHighlight({
    required this._highlight,
    required this._opacity,
    required this._color,
    required this._row,
    required this._start,
    required this._leading,
  });

  ValueListenable<ReaderHighlight?> _highlight;
  Animation<double> _opacity;
  Color _color;
  (int, int)? _row;
  int _start;
  int _leading;

  /// The highlight, while it is in this row.
  ReaderHighlight? _here;

  void update({
    required ValueListenable<ReaderHighlight?> highlight,
    required Animation<double> opacity,
    required Color color,
    required (int, int)? row,
    required int start,
    required int leading,
  }) {
    if (attached) _stop();
    _highlight = highlight;
    _opacity = opacity;
    _color = color;
    _row = row;
    _start = start;
    _leading = leading;
    if (attached) _listen();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
  }

  @override
  void detach() {
    _stop();
    super.detach();
  }

  void _listen() {
    _highlight.addListener(_changed);
    _changed();
  }

  void _stop() {
    _highlight.removeListener(_changed);
    if (_here != null) _opacity.removeListener(markNeedsPaint);
    _here = null;
  }

  void _changed() {
    final now = _highlight.value;
    final here = now != null && _row == (now.chapter, now.block) ? now : null;
    if (identical(here, _here)) return;
    if (_here == null) {
      _opacity.addListener(markNeedsPaint);
    } else if (here == null) {
      _opacity.removeListener(markNeedsPaint);
    }
    _here = here;
    markNeedsPaint();
  }

  RenderParagraph? get _paragraph {
    RenderParagraph? found;
    void visit(RenderObject object) {
      if (found != null) return;
      if (object is RenderParagraph) {
        found = object;
      } else {
        object.visitChildren(visit);
      }
    }

    visitChildren(visit);
    return found;
  }

  /// Where characters [from] to [to] of the block's text are drawn here, one
  /// rectangle for each line from its first word to its last. Empty when they
  /// are not here.
  List<Rect> linesOf(int from, int to) {
    final paragraph = _paragraph;
    if (paragraph == null || !hasSize) return const [];
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final first = math.max(from - _start, 0) + _leading;
    final last = math.min(to - _start + _leading, text.length);
    if (last <= first) return const [];
    final lines = <Rect>[];
    for (final box in paragraph.getBoxesForSelection(
      TextSelection(baseOffset: first, extentOffset: last),
    )) {
      final rect = box.toRect();
      if (rect.width <= 0) continue;
      final before = lines.isEmpty ? null : lines.last;
      if (before != null && _joins(before, rect)) {
        lines.last = before.expandToInclude(rect);
      } else {
        lines.add(rect);
      }
    }
    final toHere = paragraph.getTransformTo(this);
    return [
      for (final line in lines)
        MatrixUtils.transformRect(toHere, _trimmed(line, paragraph, text)),
    ];
  }

  /// [line] without the space the line was broken at: it hangs over the end
  /// of the words, and can be in the margin.
  static Rect _trimmed(Rect line, RenderParagraph paragraph, String text) {
    final rtl = paragraph.textDirection == TextDirection.rtl;
    final at = paragraph
        .getPositionForOffset(
          Offset(rtl ? line.left : line.right, line.center.dy),
        )
        .offset;
    for (final i in [at, at - 1]) {
      if (i < 0 || i >= text.length || text[i].trim().isNotEmpty) continue;
      for (final box in paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      )) {
        final space = box.toRect();
        if ((space.center.dy - line.center.dy).abs() > line.height / 2) {
          continue;
        }
        if (rtl && (space.left - line.left).abs() < 1) {
          return Rect.fromLTRB(space.right, line.top, line.right, line.bottom);
        }
        if (!rtl && (space.right - line.right).abs() < 1) {
          return Rect.fromLTRB(line.left, line.top, space.left, line.bottom);
        }
      }
    }
    return line;
  }

  /// Whether [b] goes on where [a] ends or begins, on the same line: a line
  /// has a box for each run of one style.
  static bool _joins(Rect a, Rect b) {
    final overlap = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
    return overlap > math.min(a.height, b.height) / 2 &&
        b.left <= a.right + 1 &&
        b.right >= a.left - 1;
  }

  /// What is painted now, for tests: one rectangle for each line.
  @visibleForTesting
  List<Rect> get painted {
    final here = _here;
    return here == null || _opacity.value <= 0
        ? const []
        : linesOf(here.start, here.end);
  }

  /// The colour it is painted with now, for tests.
  @visibleForTesting
  Color get paintedColor => _color.withValues(alpha: _color.a * _opacity.value);

  /// The same at its strongest, for tests.
  @visibleForTesting
  Color get fullColor => _color;

  @override
  void paint(PaintingContext context, Offset offset) {
    final here = _here;
    if (here != null && _opacity.value > 0) {
      // One path, so that lines that touch are not darker where they meet.
      final path = Path();
      for (final line in linesOf(here.start, here.end)) {
        path.addRRect(
          RRect.fromRectAndRadius(line.shift(offset), const Radius.circular(3)),
        );
      }
      context.canvas.drawPath(path, Paint()..color = paintedColor);
    }
    super.paint(context, offset);
  }
}
