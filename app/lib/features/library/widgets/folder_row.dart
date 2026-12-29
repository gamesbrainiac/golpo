import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

/// One folder in the Library shelf: a tile with the folder picture as large
/// as a cover, a bar with the share played, the name in full and
/// `Folder · N books · P% played`. A single tappable semantic node.
class FolderRow extends StatelessWidget {
  const FolderRow({
    super.key,
    required this.title,
    required this.bookCount,
    required this.playedFraction,
    required this.onTap,
    this.onLongPress,
    this.selected,
    this.customActions = const {},
  });

  final String title;

  /// Number of books in the folder. Shown as "1 book" or "N books".
  final int bookCount;

  /// Share of the folder's books that has been played, from 0 to 1.
  final double playedFraction;
  final VoidCallback onTap;

  /// Called on a long press (starts selection mode); null in selection mode.
  final VoidCallback? onLongPress;

  /// Whether the row is selected, or null outside selection mode.
  final bool? selected;

  /// Screen reader actions of the row (move and reorder).
  final Map<CustomSemanticsAction, VoidCallback> customActions;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final books = bookCount == 1 ? '1 book' : '$bookCount books';
    final percent = (playedFraction.clamp(0.0, 1.0) * 100).round();
    return LibraryTile(
      semanticLabel: [
        '$title, folder, $books, $percent percent played',
        if (selected != null) selected! ? 'selected' : 'not selected',
      ].join(', '),
      selected: selected,
      onTap: onTap,
      onLongPress: onLongPress,
      customActions: customActions,
      coverBuilder: (context, size) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(libraryTileRadius),
          border: Border.all(color: palette.outline),
        ),
        child: Icon(Icons.folder, size: size * 0.42, color: palette.accent),
      ),
      status: LibraryTileStatus(fraction: playedFraction, text: null),
      title: title,
      subtitle: 'Folder · $books · $percent% played',
    );
  }
}
