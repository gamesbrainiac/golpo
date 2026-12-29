import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The corner radius of a cover or folder tile in the library shelf.
const libraryTileRadius = 14.0;

/// The space between the title and the author line of a tile.
const libraryRowLineGap = 3.0;

/// How many lines a title may take before it is cut. Real titles are never
/// that long; a 500 character title must not fill the screen (a screen
/// reader still reads all of it).
const libraryTileTitleLines = 6;

/// How many lines the author and source line may take.
const libraryTileSubtitleLines = 3;

/// The width of the column at the end of a tile that holds the menu (and the
/// drag handle above it).
const libraryTileMenuWidth = 48.0;

/// The height of the progress bar of a tile.
const libraryTileBarHeight = 4.0;

/// One tile of the library shelf: a square cover as wide as the tile, a line
/// with the progress bar and the status, the title and the author and source,
/// and the actions menu beside the title.
///
/// The tile is one semantic node (button) with [semanticLabel]; the menu is its
/// own node beside it. The visible parts are excluded from semantics.
/// [RowWithActions] above the tile hands over the menu, the drag handle and
/// the selection checkbox ([RowActionsScope]); the checkbox and the handle sit
/// on the cover, the menu beside the title.
class LibraryTile extends StatefulWidget {
  const LibraryTile({
    super.key,
    required this.semanticLabel,
    required this.coverBuilder,
    required this.status,
    required this.title,
    this.subtitle = '',
    required this.onTap,
    this.onLongPress,
    this.selected,
    this.customActions = const {},
  });

  final String semanticLabel;

  /// Builds the cover, a square of the given side.
  final Widget Function(BuildContext context, double size) coverBuilder;

  /// The line under the cover (see [LibraryTileStatus]).
  final Widget status;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Whether the tile is selected, or null outside selection mode.
  final bool? selected;
  final Map<CustomSemanticsAction, VoidCallback> customActions;

  @override
  State<LibraryTile> createState() => _LibraryTileState();
}

class _LibraryTileState extends State<LibraryTile> {
  /// Ties the menu to the place beside the title, which is only known once
  /// the tile is laid out.
  final _menuLink = LayerLink();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final scope = RowActionsScope.maybeOf(context);
    final radius = BorderRadius.circular(libraryTileRadius);
    final w = widget;
    final menu = scope?.menu;
    // The menu is a control of its own beside the tile (not inside the tile's
    // tap target), so a screen reader reaches it next to the tile.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      label: w.semanticLabel,
      selected: w.selected,
      onTap: w.onTap,
      onLongPress: w.onLongPress,
      customSemanticsActions: w.customActions,
      child: Stack(
        children: [
          ExcludeSemantics(
            child: InkWell(
              onTap: w.onTap,
              onLongPress: w.onLongPress,
              borderRadius: radius,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final size = constraints.maxWidth;
                              return SizedBox(
                                width: size,
                                height: size,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    w.coverBuilder(context, size),
                                    if (w.selected ?? false)
                                      IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            borderRadius: radius,
                                            border: Border.all(
                                              color: palette.accent,
                                              width: 3,
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (scope?.checkbox case final checkbox?)
                                      PositionedDirectional(
                                        top: GolpoSpacing.xs,
                                        start: GolpoSpacing.xs,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: palette.ground.withValues(
                                              alpha: 0.7,
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                          child: checkbox,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                          Padding(
                            // The end of the line is the handle's, in the
                            // column of the menu below it.
                            padding: EdgeInsetsDirectional.only(
                              top: GolpoSpacing.md,
                              end: scope?.handle == null
                                  ? 0
                                  : libraryTileMenuWidth,
                            ),
                            child: w.status,
                          ),
                        ],
                      ),
                      // The handle stands in the column of the menu below it,
                      // at the end of the progress line; its target reaches
                      // up over the lower edge of the cover without showing
                      // there.
                      if (scope?.handle case final handle?)
                        PositionedDirectional(bottom: 0, end: 0, child: handle),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  w.title,
                                  maxLines: libraryTileTitleLines,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall,
                                ),
                                if (w.subtitle.isNotEmpty) ...[
                                  const SizedBox(height: libraryRowLineGap),
                                  Text(
                                    w.subtitle,
                                    maxLines: libraryTileSubtitleLines,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (menu != null)
                          CompositedTransformTarget(
                            link: _menuLink,
                            child: const SizedBox(
                              width: libraryTileMenuWidth,
                              height: 48,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (menu != null)
            CompositedTransformFollower(
              link: _menuLink,
              showWhenUnlinked: false,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                widthFactor: 1,
                heightFactor: 1,
                child: SizedBox(
                  width: libraryTileMenuWidth,
                  height: 48,
                  child: menu,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The line under a cover: a thin progress bar ([fraction] 0 to 1, none when
/// null) with [text] at its end. Without a fraction (a file is missing, a
/// download is due) only the text shows, so no bar says something untrue.
class LibraryTileStatus extends StatelessWidget {
  const LibraryTileStatus({super.key, required this.fraction, this.text});

  final double? fraction;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final fraction = this.fraction;
    final style = theme.textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w600,
      color: palette.textSecondary,
    );
    final text = this.text;
    // As high as a line of status text, with or without the text, so the
    // titles of tiles side by side start at the same height.
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: lineHeightOf(context, style)),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            if (fraction != null)
              Expanded(
                child: ProgressBar(
                  fraction: fraction,
                  track: palette.raised,
                  color: palette.accent,
                ),
              ),
            if (fraction != null && text != null)
              const SizedBox(width: GolpoSpacing.md),
            // The text takes the width it needs (up to most of the line) and
            // stands at the end; the bar has all the rest.
            if (text != null)
              if (fraction == null)
                Flexible(child: Text(text, style: style))
              else
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.6,
                  ),
                  child: Text(text, style: style),
                ),
          ],
        ),
      ),
    );
  }
}

/// A thin progress bar with rounded ends.
class ProgressBar extends StatelessWidget {
  const ProgressBar({
    super.key,
    required this.fraction,
    required this.track,
    required this.color,
  });

  final double fraction;
  final Color track;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(libraryTileBarHeight / 2),
      child: SizedBox(
        height: libraryTileBarHeight,
        child: ColoredBox(
          color: track,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: fraction.clamp(0.0, 1.0),
              child: ColoredBox(color: color, child: const SizedBox.expand()),
            ),
          ),
        ),
      ),
    );
  }
}
