import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo/features/player/player_sheet.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the chapter list, for tests.
const chapterListKey = ValueKey('chapter-list');

/// Key of the row of the chapter at [index] (zero-based).
ValueKey<String> chapterRowKey(int index) => ValueKey('chapter-row-$index');

/// Height of a chapter row at the default text scale; rows grow with it.
const double chapterRowHeight = 64;

/// Opens the chapter list as a modal bottom sheet.
///
/// Every chapter of the book loaded in the engine is listed in order with its
/// title, start time and duration. The current chapter is highlighted and
/// scrolled into view on open, and the highlight follows playback while the
/// sheet is open. Tapping a chapter closes the sheet, jumps to the chapter's
/// start and starts playback when it was paused. A book without chapter
/// metadata lists the fallback chapters of its timeline (one per file, or the
/// whole book).
Future<void> showChapterListSheet(BuildContext context) {
  return showPlayerSheet(context, builder: (_) => const ChapterListSheet());
}

/// The content of the chapter list sheet.
class ChapterListSheet extends ConsumerStatefulWidget {
  const ChapterListSheet({super.key});

  @override
  ConsumerState<ChapterListSheet> createState() => _ChapterListSheetState();
}

class _ChapterListSheetState extends ConsumerState<ChapterListSheet> {
  ScrollController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _jump(PlaybackEngine engine, int index) async {
    final wasPlaying = ref.read(playbackStateProvider).value?.isPlaying ?? true;
    final announce = announcerFor(context);
    Navigator.of(context).pop();
    await engine.seekToChapter(index);
    if (!wasPlaying) await engine.play();
    // The tapped row is gone with the sheet; say where the jump landed.
    final text = chapterAnnouncement(engine.state);
    if (text != null) announce(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final state = ref.watch(playbackStateProvider).value;
    final engine = ref.watch(playbackEngineProvider).value;
    final chapters = state?.timeline?.chapters ?? const <PlayableChapter>[];
    final current = state?.chapterIndex;
    // The two lines of text in a row are what sets its height: Android
    // grows a 64 point row by far less than the 16 and 12 point text in it.
    final rowHeight = fixedRowExtent(
      context,
      chapterRowHeight,
      lineHeightOf(context, theme.textTheme.bodyLarge) +
          lineHeightOf(context, theme.textTheme.bodySmall) +
          2 * GolpoSpacing.md,
    );
    final maxHeight = playerSheetMaxHeight(context);

    // The title stays; the list takes what is left of the sheet (all of a
    // short landscape window) and scrolls inside it.
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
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
                child: Text('Chapters', style: theme.textTheme.titleLarge),
              ),
            ),
          ),
          Flexible(
            child: chapters.isEmpty
                ? const SizedBox.shrink()
                // The list is as high as the sheet leaves it, which is known
                // here and not before the title is laid out.
                : LayoutBuilder(
                    builder: (context, constraints) => _list(
                      chapters: chapters,
                      current: current,
                      palette: palette,
                      rowHeight: rowHeight,
                      viewport: math.min(
                        constraints.maxHeight,
                        rowHeight * chapters.length,
                      ),
                      engine: engine,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _list({
    required List<PlayableChapter> chapters,
    required int? current,
    required GolpoPalette palette,
    required double rowHeight,
    required double viewport,
    required PlaybackEngine? engine,
  }) {
    // Centre the current chapter on open; the list is lazy, so the offset is
    // computed from the fixed row height instead of by laying rows out.
    _controller ??= ScrollController(
      initialScrollOffset: _initialOffset(
        current ?? 0,
        chapters.length,
        rowHeight,
        viewport,
      ),
    );
    return ListView.builder(
      key: chapterListKey,
      controller: _controller,
      shrinkWrap: true,
      itemExtent: rowHeight,
      itemCount: chapters.length,
      itemBuilder: (context, index) => _ChapterRow(
        index: index,
        chapter: chapters[index],
        isCurrent: index == current,
        palette: palette,
        onTap: engine == null ? null : () => unawaited(_jump(engine, index)),
      ),
    );
  }
}

double _initialOffset(int index, int count, double rowHeight, double viewport) {
  final max = math.max(0.0, rowHeight * count - viewport);
  final centred = rowHeight * index - (viewport - rowHeight) / 2;
  return centred.clamp(0.0, max);
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.index,
    required this.chapter,
    required this.isCurrent,
    required this.palette,
    required this.onTap,
  });

  final int index;
  final PlayableChapter chapter;
  final bool isCurrent;
  final GolpoPalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final length = chapter.end - chapter.start;
    final label =
        'Chapter ${index + 1}, ${chapter.title}, starts at '
        '${spokenDuration(chapter.start)}, length ${spokenDuration(length)}'
        '${isCurrent ? ', current chapter' : ''}';
    return Semantics(
      button: true,
      selected: isCurrent,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        key: chapterRowKey(index),
        color: isCurrent ? palette.raised : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GolpoSpacing.screenPadding,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: GolpoSpacing.huge,
                  child: isCurrent
                      ? Icon(Icons.graphic_eq, color: palette.accent)
                      : Text(
                          '${index + 1}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        chapter.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: isCurrent ? palette.accent : palette.text,
                          fontWeight: isCurrent
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                      Text(
                        'Starts ${formatClock(chapter.start)}',
                        maxLines: 1,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatClock(length),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.textSecondary,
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
