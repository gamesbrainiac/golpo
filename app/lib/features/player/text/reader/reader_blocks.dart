import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui show FontFeature;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, OrdinalSortKey;
import 'package:golpo/features/player/text/reader/paragraph_actions.dart'
    show paragraphActionsSemanticLabel;
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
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
    this.highlight,
    this.highlightOpacity = kAlwaysCompleteAnimation,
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

  /// The marked text, and how much of its colour is there; null where nothing
  /// is ever marked.
  final ValueListenable<ReaderHighlight?>? highlight;
  final Animation<double> highlightOpacity;

  static ReaderEnv of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReaderEnv>()!;

  @override
  bool updateShouldNotify(ReaderEnv old) =>
      !identical(old.styles, styles) ||
      old.insetUnit != insetUnit ||
      old.spacingUnit != spacingUnit ||
      old.columnWidth != columnWidth ||
      old.imageFile != imageFile ||
      old.onLink != onLink ||
      old.highlight != highlight ||
      old.highlightOpacity != highlightOpacity;
}

/// The screen-reader hint of a block with more links than
/// `CompanionTextLimits.maxLinksPerBlock`, whose later links are plain text.
const String readerLinksAsTextHint =
    'This paragraph has too many links; the later ones are shown as plain '
    'text.';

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

/// The space above [block] after [previous] in the same list, part of the
/// block's own height: its content starts below it. [extra] is added.
double readerGapAbove(
  TextBlock block,
  TextBlock? previous, {
  required ReaderTextStyles styles,
  required double spacingUnit,
  double extra = 0,
}) =>
    gapAbove(
      layout: block.layout,
      previous: previous?.layout,
      defaultGap: styles.paragraphSpacing,
      spacingUnit: spacingUnit,
    ) +
    extra +
    (previous != null && block is HeadingBlock
        ? styles.paragraphSpacing * 0.8
        : 0);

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
    this.extraActions = const [],
    this.imageOrdinal,
    this.imageCount,
    this.extraGapAbove = 0,
    this.textStart = 0,
  });

  final TextBlock block;
  final TextBlock? previous;

  /// The style of the surrounding text (body, or the quote style in a quote).
  final TextStyle base;
  final ReaderTextTap? onTextTap;

  /// More screen reader actions of the paragraph, beside "Paragraph actions"
  /// (the estimate's "I'm hearing this" and "Listen from about here"): label
  /// and what it does, each the same as its entry on the paragraph sheet.
  final List<(String, VoidCallback)> extraActions;
  final int? imageOrdinal;
  final int? imageCount;

  /// Space added above the usual gap (a new chapter's start).
  final double extraGapAbove;

  /// Where the text of [block] starts in that of its top-level block.
  final int textStart;

  @override
  State<ReaderBlockView> createState() => _ReaderBlockViewState();
}

class _ReaderBlockViewState extends State<ReaderBlockView> {
  final List<TapGestureRecognizer> _recognizers = [];

  // Defence in depth for a block over the per-block limits (task 2.27): the
  // converters split such blocks before caching and the cache read refuses
  // one, but a model handed to the reader directly is bounded here too. One
  // block never builds more than `maxSpansPerBlock` spans (the rest of the
  // text is one plain span: nothing is lost, the style of the excess is) or
  // more than `maxLinksPerBlock` links (later links are plain text, so with
  // a screen reader on the paragraph has at most that many link nodes; the
  // paragraph's hint says so). Counted per build of this block, table cells
  // together.
  int _spansLeft = 0;
  int _linksLeft = 0;
  bool _linksAsText = false;

  // Whether this build made a link: Flutter then splits the paragraph into
  // one node per fragment and link (a screen reader focuses those, not the
  // paragraph), so the actions get a node of their own (see [_textTap]).
  bool _hasLinks = false;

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
    _spansLeft = CompanionTextLimits.maxSpansPerBlock;
    _linksLeft = CompanionTextLimits.maxLinksPerBlock;
    _linksAsText = false;
    _hasLinks = false;
    final env = ReaderEnv.of(context);
    final block = widget.block;
    final layout = block.layout;
    final insets = resolveInsets(
      layout,
      unit: env.insetUnit,
      columnWidth: env.columnWidth,
    );
    final gap = readerGapAbove(
      block,
      widget.previous,
      styles: env.styles,
      spacingUnit: env.spacingUnit,
      extra: widget.extraGapAbove,
    );
    Widget content = _content(context, env, block);
    if (_linksAsText) {
      content = Semantics(hint: readerLinksAsTextHint, child: content);
    }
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
  ]) {
    final out = <InlineSpan>[];
    for (var i = 0; i < nodes.length; i++) {
      if (_spansLeft <= 0) {
        // Over the span limit: the rest of this list as one plain span.
        final rest = StringBuffer();
        for (var k = i; k < nodes.length; k++) {
          rest.write(nodes[k].plainText);
        }
        out.add(_run(rest.toString(), tap));
        break;
      }
      _spansLeft--;
      out.add(_node(env, nodes[i], tap));
    }
    return out;
  }

  TextSpan _run(String text, GestureRecognizer? tap) => TextSpan(
    text: text,
    recognizer: tap,
    mouseCursor: tap == null ? null : SystemMouseCursors.click,
  );

  // A tap recognizer belongs to the spans that hold the text (the deepest
  // span at a position answers the hit test), so a link hands its recognizer
  // down to every run inside it.
  InlineSpan _node(ReaderEnv env, TextSpanNode node, [GestureRecognizer? tap]) {
    switch (node) {
      case TextRun(:final text):
        return _run(text, tap);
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
      case LinkSpan() || NoteReferenceSpan() when _linksLeft <= 0:
        _linksAsText = true;
        return _run(node.plainText, tap);
      case LinkSpan(:final target, :final children):
        _linksLeft--;
        _hasLinks = true;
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
        _linksLeft--;
        _hasLinks = true;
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

  // A run longer than `maxUnbrokenRunChars` costs the line breaker time
  // that grows with the square of its length (a 200,000 character word took
  // 4.5 s). The converters cut such runs; a block that still has one is laid
  // out as one line the reader scrolls sideways (one line of 200,000
  // characters lays out in about 50 ms), so the text and its offsets stay
  // whole.
  bool _overlongRun(TextBlock block) {
    const max = CompanionTextLimits.maxUnbrokenRunChars;
    final text = block.plainText;
    return text.length > max && longestUnbrokenRun(text) > max;
  }

  Widget _unbroken(TextBlock block, Widget text) {
    if (!_overlongRun(block)) return text;
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: text);
  }

  /// [text], whose characters start at [start] of this block's plain text,
  /// with the highlight painted behind it.
  Widget _marked(ReaderEnv env, Widget text, {int start = 0, int leading = 0}) {
    final highlight = env.highlight;
    if (highlight == null) return text;
    return ReaderHighlightText(
      highlight: highlight,
      opacity: env.highlightOpacity,
      color: env.styles.highlight,
      start: widget.textStart + start,
      leading: leading,
      child: text,
    );
  }

  Widget _textTap(Widget child) {
    final tap = widget.onTextTap;
    if (tap == null) return child;
    return Builder(
      builder: (context) {
        void open() {
          final box = context.findRenderObject();
          if (box is RenderBox && box.attached) {
            tap(box.localToGlobal(const Offset(8, 8)));
          }
        }

        // A screen reader user reaches the paragraph actions from the actions
        // menu; a tap on the box is the gesture for everyone else.
        final actions = {
          const CustomSemanticsAction(label: paragraphActionsSemanticLabel):
              open,
          for (final (label, run) in widget.extraActions)
            CustomSemanticsAction(label: label): run,
        };
        final gesture = GestureDetector(
          behavior: HitTestBehavior.translucent,
          // Its own tap node would be an unlabelled button beside the text.
          excludeFromSemantics: true,
          onTapUp: (d) => tap(d.globalPosition),
          child: child,
        );
        if (!_hasLinks) {
          return Semantics(customSemanticsActions: actions, child: gesture);
        }
        // A paragraph with links is a node with one child per fragment and
        // link, and a screen reader focuses those children: actions on the
        // paragraph would never be offered. The same actions sit on a node
        // after the paragraph that covers it, so they are offered from the
        // place focus moves on to. It takes no touch, so the links keep
        // working.
        return Stack(
          children: [
            Semantics(sortKey: const OrdinalSortKey(0), child: gesture),
            Positioned.fill(
              child: IgnorePointer(
                child: Semantics(
                  container: true,
                  label: paragraphActionsSemanticLabel,
                  sortKey: const OrdinalSortKey(1),
                  customSemanticsActions: actions,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _content(BuildContext context, ReaderEnv env, TextBlock block) {
    final styles = env.styles;
    switch (block) {
      case ParagraphBlock():
        return _textTap(
          _unbroken(
            block,
            _marked(
              env,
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
                softWrap: !_overlongRun(block),
              ),
              leading: readerIndentChars(block),
            ),
          ),
        );
      case HeadingBlock():
        final level = block.level.clamp(1, 6);
        return Semantics(
          header: true,
          headingLevel: level,
          child: _textTap(
            _unbroken(
              block,
              _marked(
                env,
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
                  softWrap: !_overlongRun(block),
                ),
                leading: readerIndentChars(block),
              ),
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
            textStart: widget.textStart,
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
    final starts = _startsOf(block.items.map((i) => i.plainText));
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
                    textStart: widget.textStart + starts[i],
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
        child: _marked(
          env,
          Text(
            block.text,
            style: env.styles.preformatted,
            softWrap: false,
            textDirection: TextDirection.ltr,
          ),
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
    final texts = [
      for (final row in block.rows)
        [for (final cell in row) _plainOf(cell.spans)],
    ];
    final rowStarts = _startsOf(texts.map((row) => row.join('\t')));
    final cellStarts = [for (final row in texts) _startsOf(row)];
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
          for (final (r, row) in block.rows.indexed)
            TableRow(
              children: [
                for (var c = 0; c < columns; c++)
                  c < row.length
                      ? Padding(
                          padding: const EdgeInsets.all(8),
                          child: _marked(
                            env,
                            Text.rich(
                              _spans(
                                env,
                                row[c].spans,
                                row[c].header
                                    ? base.copyWith(fontWeight: FontWeight.w700)
                                    : base,
                              ),
                            ),
                            start: rowStarts[r] + cellStarts[r][c],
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

/// Where each of [texts] starts when they are joined with one character, as
/// `TextBlock.plainText` joins them.
List<int> _startsOf(Iterable<String> texts) {
  var at = 0;
  final starts = <int>[];
  for (final text in texts) {
    starts.add(at);
    at += text.length + 1;
  }
  return starts;
}

String _plainOf(List<TextSpanNode> spans) =>
    spans.map((span) => span.plainText).join();

/// Blocks of a quote or list item, one under the other with the usual gaps.
class ReaderBlockColumn extends StatelessWidget {
  const ReaderBlockColumn({
    super.key,
    required this.blocks,
    required this.base,
    this.onTextTap,
    this.textStart = 0,
  });

  final List<TextBlock> blocks;
  final TextStyle base;
  final ReaderTextTap? onTextTap;

  /// Where the text of [blocks] starts in that of the top-level block.
  final int textStart;

  @override
  Widget build(BuildContext context) {
    final starts = _startsOf(blocks.map((b) => b.plainText));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < blocks.length; i++)
          ReaderBlockView(
            block: blocks[i],
            previous: i == 0 ? null : blocks[i - 1],
            base: base,
            onTextTap: onTextTap,
            textStart: textStart + starts[i],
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
