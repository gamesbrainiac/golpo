import 'dart:typed_data';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/shell/shell_layout.dart';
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

/// The height a [BookRow] or [FolderRow] needs at the text scale of [context]
/// in a column [columnWidth] wide: its padding, the taller of the cover and
/// the lines of text, and the divider. A list of fixed-height cells
/// (`AdaptiveColumnList`) gives its cells at least this.
///
/// Where a title has so little room that the status goes under it
/// ([bookRowStacksStatus]) the title may take two lines and the text is four
/// lines, so every cell of that column is as high as four.
double libraryRowContentHeight(BuildContext context, double columnWidth) {
  final text = Theme.of(context).textTheme;
  final stacked = _titleRoomIsNarrow(
    context,
    columnWidth - libraryRowActionsWidth,
    _statusMaxWidth,
  );
  final lines =
      lineHeightOf(context, text.titleSmall) +
      libraryRowLineGap +
      lineHeightOf(context, text.bodySmall) +
      (stacked
          ? lineHeightOf(context, text.titleSmall) +
                libraryRowLineGap +
                lineHeightOf(context, text.bodySmall)
          : 0);
  return 2 * GolpoSpacing.md +
      (lines > libraryRowCoverSize ? lines : libraryRowCoverSize) +
      1;
}

/// How many characters of a title a row must be able to show before the
/// status moves under the title.
const libraryRowMinTitleCharacters = 12;

/// The width of the actions (the menu) beside a row in a column.
const libraryRowActionsWidth = 48.0;

/// The widest the trailing status of a row gets before it wraps.
const _statusMaxWidth = 96.0;

/// A reference title of [libraryRowMinTitleCharacters] ordinary characters.
const _referenceTitle = 'abcdefghijkl';

/// Whether a row [rowWidth] wide (without its actions) leaves less room for
/// the title, beside a status [statusWidth] wide, than the reference title of
/// twelve characters needs.
bool _titleRoomIsNarrow(
  BuildContext context,
  double rowWidth,
  double statusWidth,
) {
  // At the default text size the columns are as designed.
  if (ShellLayout.textGrowthOf(MediaQuery.textScalerOf(context)) <= 1) {
    return false;
  }
  final text = Theme.of(context).textTheme;
  return _titleRoom(rowWidth, statusWidth) <
      textWidthOf(context, _referenceTitle, text.titleSmall);
}

double _titleRoom(double rowWidth, double statusWidth) =>
    rowWidth -
    2 * GolpoSpacing.screenPadding -
    libraryRowCoverSize -
    2 * GolpoSpacing.xl -
    statusWidth;

/// Whether the status of a row moves under its title: the title is cut and
/// would keep fewer than [libraryRowMinTitleCharacters] characters on its line
/// beside the status, in a row [rowWidth] wide. The title then takes up to two
/// lines.
bool bookRowStacksStatus(
  BuildContext context, {
  required double rowWidth,
  required String title,
  required String status,
}) {
  if (!_titleRoomIsNarrow(context, rowWidth, _statusMaxWidth)) return false;
  final text = Theme.of(context).textTheme;
  final statusWidth = textWidthOf(context, status, _statusStyle(text, null));
  final room = _titleRoom(
    rowWidth,
    statusWidth > _statusMaxWidth ? _statusMaxWidth : statusWidth,
  );
  final kept = charactersThatFit(context, title, text.titleSmall, room);
  return kept <
      (title.length < libraryRowMinTitleCharacters
          ? title.length
          : libraryRowMinTitleCharacters);
}

TextStyle? _statusStyle(TextTheme text, GolpoPalette? palette) => text.bodySmall
    ?.copyWith(fontWeight: FontWeight.w600, color: palette?.textSecondary);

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
    this.notice,
    this.noticeSpoken,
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

  /// Something the listener should look at, shown first on the second line.
  final String? notice;

  /// [notice] as a screen reader says it, in full; null says [notice].
  final String? noticeSpoken;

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
    final subtitle = [?notice, ?author, ?source].join(' · ');
    final state = availability?.status ?? AvailabilityStatus.available;
    final needsDownload = availability?.needsDownload ?? false;
    final status = _statusText(progress, state, needsDownload);

    return Semantics(
      container: true,
      button: true,
      label: [
        title,
        ?(noticeSpoken ?? notice),
        ?author,
        ?source,
        _statusSpoken(progress, state, availability),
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
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final stacked = bookRowStacksStatus(
                        context,
                        rowWidth:
                            constraints.maxWidth +
                            2 * GolpoSpacing.screenPadding,
                        title: title,
                        status: status,
                      );
                      final statusText = Text(
                        status,
                        textWidthBasis: TextWidthBasis.longestLine,
                        style: _statusStyle(theme.textTheme, palette),
                      );
                      return Row(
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
                                  maxLines: stacked ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall,
                                ),
                                // A title with no room for twelve characters
                                // gives the status the line under it.
                                if (stacked) ...[
                                  const SizedBox(height: libraryRowLineGap),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: statusText,
                                  ),
                                ],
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
                          if (!stacked) ...[
                            const SizedBox(width: GolpoSpacing.xl),
                            ConstrainedBox(
                              // Wraps to two lines before it pushes the title
                              // (and the drag handle beside the row) out.
                              constraints: const BoxConstraints(
                                maxWidth: _statusMaxWidth,
                              ),
                              child: statusText,
                            ),
                          ],
                        ],
                      );
                    },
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

String _statusText(
  BookProgress progress,
  AvailabilityStatus state,
  bool needsDownload,
) {
  switch (state) {
    case AvailabilityStatus.missing || AvailabilityStatus.partial
        when needsDownload:
      return 'Not downloaded';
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
  BookAvailability? availability,
) {
  final needsDownload = availability?.needsDownload ?? false;
  switch (state) {
    case AvailabilityStatus.missing when needsDownload:
      return 'not downloaded to this device, cannot be played';
    case AvailabilityStatus.partial when needsDownload:
      return '${_progressSpoken(progress)}, some files not downloaded';
    case AvailabilityStatus.missing:
      return availability?.accessRemoved ?? false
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
