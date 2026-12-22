import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui show FontFeature;

import 'package:flutter/gestures.dart';
import 'package:golpo/features/player/text/reader/reader_layout.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Rendering of one block of the text model (add-companion-texts task 2.13):
// paragraphs, headings, quotes, lists, preformatted text, images, rules and
// tables, with the book's alignment, indent, margins and spacing (BlockLayout)
// in the reader's own units.

/// Called for a tap on a link or note reference.
typedef ReaderLinkTap = void Function(TextLinkTarget target);

/// Called for a tap on text that is not a link, with its global position.
typedef ReaderTextTap = void Function(Offset globalPosition);

/// What every block needs from the reader around it.
final class ReaderEnv extends InheritedWidget {
  const ReaderEnv({
    super.key,
    required this.styles,
    required this.insetUnit,
    required this.spacingUnit,
    required this.columnWidth,
    required this.imageFile,
    required this.onLink,
    required super.child,
  });

  final ReaderTextStyles styles;

  /// Pixels of one margin or indent step.
  final double insetUnit;

  /// Pixels of one spacing step.
  final double spacingUnit;

  /// Width the text column has, for capping margins and sizing images.
  final double columnWidth;

  /// The stored image file of a model path, or null.
  final String? Function(String path) imageFile;

  final ReaderLinkTap onLink;

  static ReaderEnv of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReaderEnv>()!;

  @override
  bool updateShouldNotify(ReaderEnv old) =>
      !identical(old.styles, styles) ||
      old.insetUnit != insetUnit ||
      old.spacingUnit != spacingUnit ||
      old.columnWidth != columnWidth ||
      old.imageFile != imageFile ||
      old.onLink != onLink;
}

/// The plain-text character that stands for a first-line indent: a zero-width
/// space whose letter spacing is the indent. It takes one offset in the
/// paragraph's text, which [readerIndentChars] tells position code to skip.
const String readerIndentChar = '\u200B';

/// Characters a paragraph's rendered text has before the block's own text.
int readerIndentChars(TextBlock block) {
  final hasIndent = switch (block) {
    ParagraphBlock() || HeadingBlock() => block.layout.indentSteps > 0,
    _ => false,
  };
  return hasIndent ? 1 : 0;
}

TextAlign _textAlign(BlockAlignment? a) => switch (a) {
  null || BlockAlignment.start => TextAlign.start,
  BlockAlignment.end => TextAlign.end,
  BlockAlignment.center => TextAlign.center,
  BlockAlignment.justify => TextAlign.justify,
};

AlignmentGeometry _boxAlign(BlockAlignment? a) => switch (a) {
  null ||
  BlockAlignment.start ||
  BlockAlignment.justify => AlignmentDirectional.centerStart,
  BlockAlignment.end => AlignmentDirectional.centerEnd,
  BlockAlignment.center => Alignment.center,
};

/// One block, with its margins, alignment, gap above and tap handling.
///
/// [previous] is the block before it in the same list (null for the first),
/// which sets the gap. [imageOrdinal] and [imageCount] name an image among the
/// chapter's images for its screen-reader label.
class ReaderBlockView extends StatefulWidget {
  const ReaderBlockView({
    super.key,
    required this.block,
    required this.previous,
    required this.base,
    this.onTextTap,
    this.imageOrdinal,
    this.imageCount,
    this.extraGapAbove = 0,
  });

  final TextBlock block;
  final TextBlock? previous;

  /// The style of the surrounding text (body, or the quote style in a quote).
  final TextStyle base;
  final ReaderTextTap? onTextTap;
  final int? imageOrdinal;
  final int? imageCount;

  /// Space added above the usual gap (a new chapter's start).
  final double extraGapAbove;

  @override
  State<ReaderBlockView> createState() => _ReaderBlockViewState();
}

class _ReaderBlockViewState extends State<ReaderBlockView> {
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final env = ReaderEnv.of(context);
    final block = widget.block;
    final layout = block.layout;
    final insets = resolveInsets(
      layout,
      unit: env.insetUnit,
      columnWidth: env.columnWidth,
    );
    final gap =
        gapAbove(
          layout: layout,
          previous: widget.previous?.layout,
          defaultGap: env.styles.paragraphSpacing,
          spacingUnit: env.spacingUnit,
        ) +
        widget.extraGapAbove +
        (widget.previous != null && block is HeadingBlock
            ? env.styles.paragraphSpacing * 0.8
            : 0);
    Widget content = _content(context, env, block);
    if (block is! ParagraphBlock && block is! HeadingBlock) {
      // Alignment of a box block (image, rule, preformatted, table); quotes
      // and lists fill the column.
      if (block is TextImageBlock ||
          block is HorizontalRuleBlock ||
          block is PreformattedBlock ||
          block is TableBlock) {
        content = Align(
          alignment: _boxAlign(layout.alignment),
          widthFactor: null,
          child: content,
        );
      }
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: gap,
        start: insets.start,
        end: insets.end,
      ),
      child: content,
    );
  }

  TextSpan _spans(
    ReaderEnv env,
    List<TextSpanNode> nodes,
    TextStyle base, {
    double indent = 0,
  }) {
    final children = <InlineSpan>[
      if (indent > 0)
        TextSpan(
          text: readerIndentChar,
          style: TextStyle(letterSpacing: indent),
        ),
      ..._nodes(env, nodes),
    ];
    return TextSpan(style: base, children: children);
  }

  List<InlineSpan> _nodes(
    ReaderEnv env,
    List<TextSpanNode> nodes, [
    GestureRecognizer? tap,
  ]) => [for (final node in nodes) _node(env, node, tap)];

  // A tap recognizer belongs to the spans that hold the text (the deepest
  // span at a position answers the hit test), so a link hands its recognizer
  // down to every run inside it.
  InlineSpan _node(ReaderEnv env, TextSpanNode node, [GestureRecognizer? tap]) {
    switch (node) {
      case TextRun(:final text):
        return TextSpan(
          text: text,
          recognizer: tap,
          mouseCursor: tap == null ? null : SystemMouseCursors.click,
        );
      case LineBreakSpan():
        return const TextSpan(text: '\n');
      case StyledSpan(:final style, :final children):
        final kids = _nodes(env, children, tap);
        return switch (style) {
          TextSpanStyle.emphasis => TextSpan(
            style: const TextStyle(fontStyle: FontStyle.italic),
            children: kids,
          ),
          TextSpanStyle.strong => TextSpan(
            style: const TextStyle(fontWeight: FontWeight.w700),
            children: kids,
          ),
          TextSpanStyle.superscript => TextSpan(
            style: TextStyle(
              fontSize: (env.styles.body.fontSize ?? 18) * 0.75,
              fontFeatures: const [ui.FontFeature.superscripts()],
            ),
            children: kids,
          ),
          TextSpanStyle.subscript => TextSpan(
            style: TextStyle(
              fontSize: (env.styles.body.fontSize ?? 18) * 0.75,
              fontFeatures: const [ui.FontFeature.subscripts()],
            ),
            children: kids,
          ),
        };
      case LinkSpan(:final target, :final children):
        final link = env.styles.link;
        return TextSpan(
          style: TextStyle(
            color: link.color,
            decoration: link.decoration,
            decorationColor: link.decorationColor,
          ),
          children: _nodes(env, children, _recognizer(env, target)),
        );
      case NoteReferenceSpan(:final target, :final children):
        final marker = env.styles.footnoteMarker;
        return TextSpan(
          style: TextStyle(
            color: marker.color,
            fontSize: marker.fontSize,
            fontWeight: marker.fontWeight,
            decoration: TextDecoration.underline,
            decorationColor: marker.color,
          ),
          children: _nodes(env, children, _recognizer(env, target)),
        );
    }
  }

  TapGestureRecognizer _recognizer(ReaderEnv env, TextLinkTarget target) {
    final r = TapGestureRecognizer()..onTap = () => env.onLink(target);
    _recognizers.add(r);
    return r;
  }

  Widget _textTap(Widget child) {
    final tap = widget.onTextTap;
    if (tap == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: (d) => tap(d.globalPosition),
      child: child,
    );
  }

  Widget _content(BuildContext context, ReaderEnv env, TextBlock block) {
    final styles = env.styles;
    switch (block) {
      case ParagraphBlock():
        return _textTap(
          Text.rich(
            _spans(
              env,
              block.spans,
              widget.base,
              indent: resolveIndent(
                block.layout,
                unit: env.insetUnit,
                columnWidth: env.columnWidth,
              ),
            ),
            textAlign: _textAlign(block.layout.alignment),
          ),
        );
      case HeadingBlock():
        final level = block.level.clamp(1, 6);
        return Semantics(
          header: true,
          headingLevel: level,
          child: _textTap(
            Text.rich(
              _spans(
                env,
                block.spans,
                styles.heading(level),
                indent: resolveIndent(
                  block.layout,
                  unit: env.insetUnit,
                  columnWidth: env.columnWidth,
                ),
              ),
              textAlign: _textAlign(block.layout.alignment),
            ),
          ),
        );
      case BlockQuoteBlock():
        final palette =
            Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
        return Container(
          padding: const EdgeInsetsDirectional.only(start: 14),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: palette.outline, width: 3),
            ),
          ),
          child: ReaderBlockColumn(
            blocks: block.blocks,
            base: styles.blockQuote,
            onTextTap: widget.onTextTap,
          ),
        );
      case ListBlock():
        return _list(context, env, block);
      case PreformattedBlock():
        return _preformatted(env, block);
      case HorizontalRuleBlock():
        final palette =
            Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
        return ExcludeSemantics(
          child: SizedBox(
            height: 1,
            width: double.infinity,
            child: ColoredBox(color: palette.outline),
          ),
        );
      case TextImageBlock():
        return ReaderImage(
          block: block,
          ordinal: widget.imageOrdinal,
          count: widget.imageCount,
        );
      case TableBlock():
        return _table(context, env, block);
    }
  }

  Widget _list(BuildContext context, ReaderEnv env, ListBlock block) {
    final base = widget.base;
    final scaler = MediaQuery.textScalerOf(context);
    final size = scaler.scale(base.fontSize ?? 18);
    final lastNumber = block.start + block.items.length - 1;
    final digits = block.ordered ? '$lastNumber.'.length : 1;
    final markerWidth = size * (block.ordered ? digits * 0.62 + 0.6 : 1.2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < block.items.length; i++)
          Padding(
            padding: EdgeInsets.only(
              top: i == 0 ? 0 : env.styles.paragraphSpacing * 0.5,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: markerWidth,
                  child: block.ordered
                      ? Text(
                          '${block.start + i}.',
                          style: base,
                          textAlign: TextAlign.end,
                        )
                      : ExcludeSemantics(
                          child: Text(
                            '\u2022',
                            style: base,
                            textAlign: TextAlign.end,
                          ),
                        ),
                ),
                SizedBox(width: size * 0.5),
                Expanded(
                  child: ReaderBlockColumn(
                    blocks: block.items[i].blocks,
                    base: base,
                    onTextTap: widget.onTextTap,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _preformatted(ReaderEnv env, PreformattedBlock block) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: env.styles.selectionBackground,
        borderRadius: BorderRadius.circular(6),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        child: Text(
          block.text,
          style: env.styles.preformatted,
          softWrap: false,
          textDirection: TextDirection.ltr,
        ),
      ),
    );
  }

  Widget _table(BuildContext context, ReaderEnv env, TableBlock block) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final columns = block.rows.fold<int>(0, (m, r) => math.max(m, r.length));
    if (columns == 0) return const SizedBox.shrink();
    final cap = math.max(80.0, env.columnWidth * 0.8);
    final base = env.styles.body.copyWith(
      fontSize: (env.styles.body.fontSize ?? 18) * 0.9,
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: MaxColumnWidth(
          const IntrinsicColumnWidth(),
          FixedColumnWidth(cap),
        ),
        border: TableBorder.all(color: palette.outline, width: 0.5),
        children: [
          for (final row in block.rows)
            TableRow(
              children: [
                for (var c = 0; c < columns; c++)
                  c < row.length
                      ? Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text.rich(
                            _spans(
                              env,
                              row[c].spans,
                              row[c].header
                                  ? base.copyWith(fontWeight: FontWeight.w700)
                                  : base,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
              ],
            ),
        ],
      ),
    );
  }
}

/// Blocks of a quote or list item, one under the other with the usual gaps.
class ReaderBlockColumn extends StatelessWidget {
  const ReaderBlockColumn({
    super.key,
    required this.blocks,
    required this.base,
    this.onTextTap,
  });

  final List<TextBlock> blocks;
  final TextStyle base;
  final ReaderTextTap? onTextTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < blocks.length; i++)
          ReaderBlockView(
            block: blocks[i],
            previous: i == 0 ? null : blocks[i - 1],
            base: base,
            onTextTap: onTextTap,
          ),
      ],
    );
  }
}

/// An image from the text's own folder. The space is reserved from the
/// stated size before the file decodes, a broken or missing file shows its
/// alternative text, and nothing is ever fetched from an address.
class ReaderImage extends StatefulWidget {
  const ReaderImage({super.key, required this.block, this.ordinal, this.count});

  final TextImageBlock block;
  final int? ordinal;
  final int? count;

  @override
  State<ReaderImage> createState() => _ReaderImageState();
}

class _ReaderImageState extends State<ReaderImage> {
  bool _failed = false;

  void _markFailed() {
    if (_failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void didUpdateWidget(ReaderImage old) {
    super.didUpdateWidget(old);
    if (old.block.path != widget.block.path) _failed = false;
  }

  @override
  Widget build(BuildContext context) {
    final env = ReaderEnv.of(context);
    final block = widget.block;
    final alt = block.altText.trim();
    final label = alt.isNotEmpty
        ? alt
        : widget.ordinal != null && widget.count != null
        ? 'Illustration ${widget.ordinal} of ${widget.count}'
        : 'Illustration';
    final path = env.imageFile(block.path);
    if (path == null || _failed) {
      return Semantics(
        label: label,
        image: true,
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              alt.isNotEmpty ? alt : 'Illustration',
              style: env.styles.caption,
            ),
          ),
        ),
      );
    }
    final w = block.width;
    final h = block.height;
    final known = w != null && h != null && w > 0 && h > 0;
    final aspect = known ? w / h : readerUnknownImageAspect;
    final maxWidth = known ? w.toDouble() : double.infinity;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = math.max(1, (env.columnWidth * dpr).round());
    final column = env.columnWidth;
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            var width = math.min(
              constraints.maxWidth.isFinite ? constraints.maxWidth : column,
              maxWidth,
            );
            final maxHeight = column * readerMaxImageHeightFactor;
            if (width / aspect > maxHeight) width = maxHeight * aspect;
            return SizedBox(
              width: width,
              child: AspectRatio(
                aspectRatio: aspect,
                child: Image.file(
                  File(path),
                  cacheWidth: cacheWidth,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) {
                    _markFailed();
                    return const SizedBox.shrink();
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
