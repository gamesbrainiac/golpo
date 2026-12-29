import 'dart:typed_data';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/book_highlight.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

/// How many characters of a title a row must be able to show before the
/// status moves under the title.
const compactRowMinTitleCharacters = 12;

/// The widest the trailing status of a row gets before it wraps.
const _statusMaxWidth = 96.0;

/// A reference title of [compactRowMinTitleCharacters] ordinary characters.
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
    compactRowCoverSize -
    2 * GolpoSpacing.xl -
    statusWidth;

/// Whether the status of a row moves under its title: the title is cut and
/// would keep fewer than [compactRowMinTitleCharacters] characters on its line
/// beside the status, in a row [rowWidth] wide. The title then takes up to two
/// lines.
bool compactRowStacksStatus(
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
      (title.length < compactRowMinTitleCharacters
          ? title.length
          : compactRowMinTitleCharacters);
}

TextStyle? _statusStyle(TextTheme text, Color? color) =>
    text.bodySmall?.copyWith(fontWeight: FontWeight.w600, color: color);

/// The side of the cover of a compact row.
const compactRowCoverSize = 52.0;

/// One book in the Library list: cover, title, `author · source` subtitle and
/// a trailing progress status. A single tappable semantic node.
class CompactBookRow extends StatelessWidget {
  const CompactBookRow({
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
    this.highlight,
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

  /// How the book is highlighted, or null for a book that is not.
  final BookHighlight? highlight;

  /// Screen reader actions of the row (move and reorder).
  final Map<CustomSemanticsAction, VoidCallback> customActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final author = presentText(this.author);
    final source = presentText(sourceLabel);
    final subtitle = [?notice, ?author, ?source].join(' · ');
    final state = availability?.status ?? AvailabilityStatus.available;
    final needsDownload = availability?.needsDownload ?? false;
    final highlighted = highlight != null;
    final status = bookStatusText(progress, state, needsDownload);

    return Semantics(
      container: true,
      button: true,
      label: [
        highlight?.label(title) ?? title,
        ?(noticeSpoken ?? notice),
        ?author,
        ?source,
        bookStatusSpoken(progress, state, availability),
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
                      final stacked = compactRowStacksStatus(
                        context,
                        rowWidth:
                            constraints.maxWidth +
                            2 * GolpoSpacing.screenPadding,
                        title: title,
                        status: status,
                      );
                      final words = Text(
                        status,
                        textWidthBasis: TextWidthBasis.longestLine,
                        style: _statusStyle(
                          theme.textTheme,
                          highlighted
                              ? palette.onPlayingSecondary
                              : palette.textSecondary,
                        ),
                      );
                      final statusText = highlight == BookHighlight.playing
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const NowPlayingSymbol(),
                                const SizedBox(width: GolpoSpacing.xs),
                                Flexible(child: words),
                              ],
                            )
                          : words;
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
                                  style: highlighted
                                      ? theme.textTheme.titleSmall?.copyWith(
                                          color: palette.onPlaying,
                                        )
                                      : theme.textTheme.titleSmall,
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
                                    style: highlighted
                                        ? theme.textTheme.bodySmall?.copyWith(
                                            color: palette.onPlayingSecondary,
                                          )
                                        : theme.textTheme.bodySmall,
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
              Container(
                height: 1,
                // The highlight has an edge of its own.
                color: highlighted ? null : palette.divider,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Trims [value]; null when it is absent or blank, so the part is omitted.
String? presentText(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}
