import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/library_tile.dart'
    show libraryRowLineGap;
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// One folder in the Library list: a folder tile in place of a cover, the
/// name, `Folder · N books · P% played` and a trailing chevron. A single
/// tappable semantic node.
class CompactFolderRow extends StatelessWidget {
  const CompactFolderRow({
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
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final books = bookCount == 1 ? '1 book' : '$bookCount books';
    final percent = (playedFraction.clamp(0.0, 1.0) * 100).round();

    return Semantics(
      container: true,
      button: true,
      label: [
        '$title, folder, $books, $percent percent played',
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
                      Container(
                        width: 52,
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(GolpoRadii.sm),
                          border: Border.all(color: palette.outline),
                        ),
                        child: Icon(
                          Icons.folder,
                          size: 24,
                          color: palette.accent,
                        ),
                      ),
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
                            const SizedBox(height: libraryRowLineGap),
                            Text(
                              'Folder · $books · $percent% played',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: GolpoSpacing.xl),
                      Icon(Icons.chevron_right, size: 18, color: palette.muted),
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
