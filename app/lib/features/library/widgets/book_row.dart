import 'dart:typed_data';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Reading progress of a book, as shown in its trailing status.
sealed class BookProgress {
  const BookProgress();
}

/// Not started: shown as "New".
final class BookNotStarted extends BookProgress {
  const BookNotStarted();
}

/// In progress at [fraction] (0 to 1): shown as a percentage.
final class BookInProgress extends BookProgress {
  const BookInProgress(this.fraction);

  final double fraction;
}

/// Finished: shown as "Done".
final class BookFinished extends BookProgress {
  const BookFinished();
}

/// The height a [BookRow] or [FolderRow] needs at the text scale of [context]:
/// its padding, the taller of the cover and the two lines of text, and the
/// divider. A list of fixed-height cells (`AdaptiveColumnList`) gives its cells
/// at least this.
double libraryRowContentHeight(BuildContext context) {
  final text = Theme.of(context).textTheme;
  final lines =
      lineHeightOf(context, text.titleSmall) +
      libraryRowLineGap +
      lineHeightOf(context, text.bodySmall);
  return 2 * GolpoSpacing.md +
      (lines > libraryRowCoverSize ? lines : libraryRowCoverSize) +
      1;
}

/// The space between the title and the subtitle of a row.
const libraryRowLineGap = 3.0;

/// The side of the cover or folder tile of a row.
const libraryRowCoverSize = 52.0;

/// One book in the Library list: cover, title, `author · source` subtitle and
/// a trailing progress status. A single tappable semantic node.
class BookRow extends StatelessWidget {
  const BookRow({
    super.key,
    required this.title,
    this.author,
    this.sourceLabel,
    this.imageBytes,
    required this.progress,
    this.availability,
    required this.onTap,
    this.onLongPress,
    this.selected,
    this.customActions = const {},
  });

  final String title;
  final String? author;
  final String? sourceLabel;
  final Uint8List? imageBytes;
  final BookProgress progress;

  /// What is known about the book's files; null counts as available.
  final BookAvailability? availability;
  final VoidCallback onTap;

  /// Called on a long press (starts selection mode); null in selection mode.
  final VoidCallback? onLongPress;

  /// Whether the row is selected, or null outside selection mode.
  final bool? selected;

  /// Screen reader actions of the row (move and reorder).
  final Map<CustomSemanticsAction, VoidCallback> customActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final author = _present(this.author);
    final source = _present(sourceLabel);
    final subtitle = [?author, ?source].join(' · ');
    final state = availability?.status ?? AvailabilityStatus.available;
    final status = _statusText(progress, state);

    return Semantics(
      container: true,
      button: true,
      label: [
        title,
        ?author,
        ?source,
        _statusSpoken(progress, state, availability?.accessRemoved ?? false),
        if (selected != null) selected! ? 'selected' : 'not selected',
      ].join(', '),
      selected: selected,
      onTap: onTap,
      onLongPress: onLongPress,
      customSemanticsActions: customActions,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: GolpoSizes.listRowHeight,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GolpoSpacing.screenPadding,
                    vertical: GolpoSpacing.md,
                  ),
                  child: Row(
                    children: [
                      BookCover(title: title, imageBytes: imageBytes),
                      const SizedBox(width: GolpoSpacing.xl),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: libraryRowLineGap),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: GolpoSpacing.xl),
                      ConstrainedBox(
                        // Wraps to two lines before it pushes the title (and
                        // the drag handle beside the row) out of the row.
                        constraints: const BoxConstraints(maxWidth: 96),
                        child: Text(
                          status,
                          textWidthBasis: TextWidthBasis.longestLine,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(height: 1, color: palette.divider),
            ],
          ),
        ),
      ),
    );
  }
}

/// Trims [value]; null when it is absent or blank, so the part is omitted.
String? _present(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

String _statusText(BookProgress progress, AvailabilityStatus state) {
  switch (state) {
    case AvailabilityStatus.missing:
      return 'File missing';
    case AvailabilityStatus.partial:
      return 'Partly missing';
    case AvailabilityStatus.available:
      return _progressText(progress);
  }
}

String _progressText(BookProgress progress) => switch (progress) {
  BookNotStarted() => 'New',
  BookInProgress(:final fraction) => '${_percent(fraction)}%',
  BookFinished() => 'Done',
};

String _statusSpoken(
  BookProgress progress,
  AvailabilityStatus state,
  bool accessRemoved,
) {
  switch (state) {
    case AvailabilityStatus.missing:
      return accessRemoved
          ? 'file missing, access to it was removed, cannot be played'
          : 'file missing, cannot be played';
    case AvailabilityStatus.partial:
      return '${_progressSpoken(progress)}, some files missing';
    case AvailabilityStatus.available:
      return _progressSpoken(progress);
  }
}

String _progressSpoken(BookProgress progress) => switch (progress) {
  BookNotStarted() => 'not started',
  BookInProgress(:final fraction) => '${_percent(fraction)} percent played',
  BookFinished() => 'finished',
};

int _percent(double fraction) => (fraction.clamp(0.0, 1.0) * 100).round();
