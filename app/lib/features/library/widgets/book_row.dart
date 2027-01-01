import 'dart:typed_data';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/book_highlight.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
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

  @override
  bool operator ==(Object other) =>
      other is BookInProgress && other.fraction == fraction;

  @override
  int get hashCode => fraction.hashCode;
}

/// Finished: shown as "Done".
final class BookFinished extends BookProgress {
  const BookFinished();
}

/// One book in the Library shelf: a tile with a square cover, a progress bar
/// with the status ("New", "62%", "Done", or the text of a problem with its
/// files and no bar), the title in full, `author · source` and, from
/// [RowWithActions] above it, the actions menu. A single tappable semantic
/// node (see [LibraryTile]).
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
    this.highlight,
    this.hasText = false,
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

  /// Whether the book has a linked companion text: a symbol on the cover and
  /// "has a text" in the spoken label.
  final bool hasText;

  /// Screen reader actions of the row (move and reorder).
  final Map<CustomSemanticsAction, VoidCallback> customActions;

  @override
  Widget build(BuildContext context) {
    final author = presentText(this.author);
    final source = presentText(sourceLabel);
    final subtitle = [?notice, ?author, ?source].join(' · ');
    final state = availability?.status ?? AvailabilityStatus.available;
    final needsDownload = availability?.needsDownload ?? false;
    return LibraryTile(
      semanticLabel: [
        highlight?.label(title) ?? title,
        ?(noticeSpoken ?? notice),
        ?author,
        ?source,
        if (hasText) 'has a text',
        bookStatusSpoken(progress, state, availability),
        if (selected != null) selected! ? 'selected' : 'not selected',
      ].join(', '),
      selected: selected,
      highlighted: highlight != null,
      hasText: hasText,
      onTap: onTap,
      onLongPress: onLongPress,
      customActions: customActions,
      coverBuilder: (context, size) => BookCover(
        title: title,
        imageBytes: imageBytes,
        size: size,
        radius: libraryTileRadius,
      ),
      status: LibraryTileStatus(
        // A book whose files are missing says so and shows no bar.
        fraction: state == AvailabilityStatus.available
            ? bookProgressFraction(progress)
            : null,
        text: bookStatusText(progress, state, needsDownload),
        highlight: highlight,
      ),
      title: title,
      subtitle: subtitle,
    );
  }
}

/// How far along [progress] is, 0 to 1.
double bookProgressFraction(BookProgress progress) => switch (progress) {
  BookNotStarted() => 0,
  BookInProgress(:final fraction) => fraction.clamp(0.0, 1.0),
  BookFinished() => 1,
};

/// Trims [value]; null when it is absent or blank, so the part is omitted.
String? presentText(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

String bookStatusText(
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
      return bookProgressText(progress);
  }
}

String bookProgressText(BookProgress progress) => switch (progress) {
  BookNotStarted() => 'New',
  BookInProgress(:final fraction) => '${bookPercent(fraction)}%',
  BookFinished() => 'Done',
};

String bookStatusSpoken(
  BookProgress progress,
  AvailabilityStatus state,
  BookAvailability? availability,
) {
  final needsDownload = availability?.needsDownload ?? false;
  switch (state) {
    case AvailabilityStatus.missing when needsDownload:
      return 'not downloaded to this device, cannot be played';
    case AvailabilityStatus.partial when needsDownload:
      return '${bookProgressSpoken(progress)}, some files not downloaded';
    case AvailabilityStatus.missing:
      return availability?.accessRemoved ?? false
          ? 'file missing, access to it was removed, cannot be played'
          : 'file missing, cannot be played';
    case AvailabilityStatus.partial:
      return '${bookProgressSpoken(progress)}, some files missing';
    case AvailabilityStatus.available:
      return bookProgressSpoken(progress);
  }
}

String bookProgressSpoken(BookProgress progress) => switch (progress) {
  BookNotStarted() => 'not started',
  BookInProgress(:final fraction) => '${bookPercent(fraction)} percent played',
  BookFinished() => 'finished',
};

int bookPercent(double fraction) => (fraction.clamp(0.0, 1.0) * 100).round();
