import 'dart:math' as math;

import 'package:golpo/features/player/text/chrome/reader_chrome_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The text contents sheet (add-companion-texts task 2.14, spec "Reader chrome
// and gestures"): the entries of the text in order, the current one
// highlighted and scrolled into view when the sheet opens, a tap jumping to
// the entry and closing the sheet. The list is lazy with a fixed row height
// (scaled with the system text size), so a table of thousands of entries
// costs nothing until it is scrolled.

/// Key of the contents list.
const readerContentsListKey = ValueKey('reader-contents-list');

/// Key of the row of the entry at [index] (zero-based).
ValueKey<String> readerContentsRowKey(int index) =>
    ValueKey('reader-contents-row-$index');

/// Height of a row at the default text scale; rows grow with the text.
const double readerContentsRowHeight = 64;

/// One line of the contents.
final class ReaderContentsEntry {
  const ReaderContentsEntry({
    required this.title,
    required this.target,
    this.depth = 0,
    this.whole = false,
  });

  /// Plain text, already cleaned with `readerPlainTitle`.
  final String title;

  /// Where choosing the entry goes: a chapter start, or a place inside a
  /// chapter for an entry that points at an anchor.
  final TextLocation target;

  /// Nesting; each level indents the row, down to `readerContentsMaxDepth`.
  final int depth;

  /// The single "Whole text" fallback entry.
  final bool whole;
}

/// The entries of [manifest]: one per chapter, or the single "Whole text"
/// entry for a text with one chapter or none.
List<ReaderContentsEntry> readerContentsOf(TextManifest manifest) {
  final chapters = manifest.chapters;
  if (chapters.length <= 1) {
    return const [
      ReaderContentsEntry(
        title: readerWholeTextTitle,
        target: TextLocation.start,
        whole: true,
      ),
    ];
  }
  return [
    for (var i = 0; i < chapters.length; i++)
      ReaderContentsEntry(
        title: readerPlainTitle(chapters[i].title).isEmpty
            ? 'Chapter ${i + 1}'
            : readerPlainTitle(chapters[i].title),
        target: TextLocation(chapterIndex: i),
      ),
  ];
}

/// The index of the entry that holds [at]: the last entry at or before it,
/// else the first.
int readerCurrentEntry(List<ReaderContentsEntry> entries, TextLocation? at) {
  if (at == null) return 0;
  var current = 0;
  for (var i = 0; i < entries.length; i++) {
    if (entries[i].target <= at) current = i;
  }
  return current;
}

/// Opens the contents as a modal bottom sheet. [onPick] gets the target of
/// the chosen entry after the sheet has closed.
Future<void> showReaderContentsSheet(
  BuildContext context, {
  required List<ReaderContentsEntry> entries,
  required int current,
  required int chapterCount,
  required ValueChanged<TextLocation> onPick,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ReaderContentsSheet(
      entries: entries,
      current: current,
      chapterCount: chapterCount,
      onPick: onPick,
    ),
  );
}

/// The content of the contents sheet.
class ReaderContentsSheet extends StatefulWidget {
  const ReaderContentsSheet({
    super.key,
    required this.entries,
    required this.current,
    required this.chapterCount,
    required this.onPick,
  });

  final List<ReaderContentsEntry> entries;
  final int current;

  /// How many chapters the text has, for "Chapter 3 of 12".
  final int chapterCount;
  final ValueChanged<TextLocation> onPick;

  @override
  State<ReaderContentsSheet> createState() => _ReaderContentsSheetState();
}

class _ReaderContentsSheetState extends State<ReaderContentsSheet> {
  ScrollController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _pick(ReaderContentsEntry entry) {
    Navigator.of(context).pop();
    widget.onPick(entry.target);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    // A title of two lines sets the height: see `fixedRowExtent`.
    final rowHeight = fixedRowExtent(
      context,
      readerContentsRowHeight,
      2 * lineHeightOf(context, theme.textTheme.bodyLarge) +
          2 * GolpoSpacing.md,
    );
    final maxHeight = MediaQuery.sizeOf(context).height * 0.7;
    final count = widget.entries.length;
    final height = math.min(maxHeight, rowHeight * count);
    final max = math.max(0.0, rowHeight * count - height);
    _controller ??= ScrollController(
      initialScrollOffset:
          (rowHeight * widget.current - (height - rowHeight) / 2).clamp(
            0.0,
            max,
          ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GolpoSpacing.screenPadding,
            0,
            GolpoSpacing.screenPadding,
            GolpoSpacing.md,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              header: true,
              child: Text(
                readerContentsHeading,
                style: theme.textTheme.titleLarge,
              ),
            ),
          ),
        ),
        // Flexible: in a short slot at large text the list takes what is left
        // under the heading instead of overflowing it.
        Flexible(
          child: SizedBox(
            height: height,
            child: ListView.builder(
              key: readerContentsListKey,
              controller: _controller,
              itemExtent: rowHeight,
              itemCount: count,
              itemBuilder: (context, index) => _Row(
                index: index,
                entry: widget.entries[index],
                chapterCount: widget.chapterCount,
                isCurrent: index == widget.current,
                palette: palette,
                onTap: () => _pick(widget.entries[index]),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Width of the number / marker column.
const double _leading = 40;

class _Row extends StatelessWidget {
  const _Row({
    required this.index,
    required this.entry,
    required this.chapterCount,
    required this.isCurrent,
    required this.palette,
    required this.onTap,
  });

  final int index;
  final ReaderContentsEntry entry;
  final int chapterCount;
  final bool isCurrent;
  final GolpoPalette palette;
  final VoidCallback onTap;

  /// One sentence: where the entry is, its title, and whether it is the
  /// current one, in words.
  String get _label {
    final base = entry.whole
        ? entry.title
        : entry.depth == 0
        ? 'Chapter ${entry.target.chapterIndex + 1} of $chapterCount, '
              '${entry.title}'
        : 'Section, ${entry.title}';
    return isCurrent ? '$base, current chapter' : base;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final depth = math.min(entry.depth, readerContentsMaxDepth);
    return Semantics(
      button: true,
      selected: isCurrent,
      label: _label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        key: readerContentsRowKey(index),
        color: isCurrent ? palette.raised : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: GolpoSpacing.screenPadding + depth * 16.0,
              end: GolpoSpacing.screenPadding,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: _leading,
                  child: isCurrent
                      ? Icon(Icons.menu_book, color: palette.accent)
                      : entry.whole
                      ? null
                      : Text(
                          '${entry.target.chapterIndex + 1}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                ),
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: isCurrent ? palette.accent : palette.text,
                      fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
