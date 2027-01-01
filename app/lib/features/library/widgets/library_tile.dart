import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/library/widgets/book_highlight.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/adaptive_columns.dart' show shelfTileBleed;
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

/// Key of the background of a tile; it has a colour when highlighted.
const libraryTileHighlightKey = ValueKey('library-tile-highlight');

/// The height of the progress bar of a tile.
const libraryTileBarHeight = 4.0;

/// Key of the symbol that says a book has a companion text.
const libraryTileTextSymbolKey = ValueKey('library-tile-text-symbol');

/// The side of the disc of the text symbol, and its distance from the top and
/// the end edge of the cover. Logical pixels: they do not grow with the text.
const libraryTileTextSymbolSize = 32.0;
const libraryTileTextSymbolInset = 8.0;

/// The disc of the text symbol: the same dark in both themes, because it
/// stands on a cover and not on the page.
const _textSymbolDisc = Color(0xC710131A);

/// One tile of the library shelf: a square cover as wide as the tile, a line
/// with the progress bar and the status, the title and the author and source,
/// and the actions menu beside the title.
///
/// The tile is one semantic node (button) with [semanticLabel]; the menu is its
/// own node beside it. The visible parts are excluded from semantics.
/// [RowWithActions] above the tile hands over the menu, the drag handle and
/// the selection checkbox ([RowActionsScope]); the checkbox and the handle sit
/// on the cover, the menu beside the title.
///
/// A [highlighted] tile has a coloured background that reaches
/// [shelfTileBleed] beyond it on every side, so its cover keeps the size and
/// place of its neighbours' covers.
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
    this.highlighted = false,
    this.hasText = false,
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

  /// Whether the tile stands on the highlight colour.
  final bool highlighted;

  /// Whether the book has a companion text: a symbol sits on the cover's top
  /// end corner. Decoration only, no control and not in the semantics (the
  /// [semanticLabel] says it).
  final bool hasText;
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
      child: DecoratedBox(
        key: libraryTileHighlightKey,
        // The background, and as much of it again around the tile.
        decoration: w.highlighted
            ? BoxDecoration(
                color: palette.playing,
                // The shadow keeps this radius for its own, outer edge.
                borderRadius: BorderRadius.circular(
                  libraryTileRadius + shelfTileBleed - 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: palette.playing,
                    spreadRadius: shelfTileBleed,
                  ),
                ],
              )
            : const BoxDecoration(),
        child: Stack(
          children: [
            // Its own material, so a touch shows above the highlight.
            Material(
              key: const ValueKey('library-tile-content'),
              type: MaterialType.transparency,
              child: ExcludeSemantics(
                child: InkWell(
                  onTap: w.onTap,
                  // Where a hold lifts the tile, letting go without moving is
                  // the long press.
                  onLongPress: scope?.liftable ?? false ? null : w.onLongPress,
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
                                                  color: w.highlighted
                                                      ? palette.onPlaying
                                                      : palette.accent,
                                                  width: 3,
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (w.hasText)
                                          const PositionedDirectional(
                                            top: libraryTileTextSymbolInset,
                                            end: libraryTileTextSymbolInset,
                                            child: _TextSymbol(),
                                          ),
                                        if (scope?.checkbox
                                            case final checkbox?)
                                          PositionedDirectional(
                                            top: GolpoSpacing.xs,
                                            start: GolpoSpacing.xs,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: palette.ground
                                                    .withValues(alpha: 0.7),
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
                            PositionedDirectional(
                              bottom: 0,
                              end: 0,
                              child: handle,
                            ),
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
                                      style: w.highlighted
                                          ? theme.textTheme.titleSmall
                                                ?.copyWith(
                                                  color: palette.onPlaying,
                                                )
                                          : theme.textTheme.titleSmall,
                                    ),
                                    if (w.subtitle.isNotEmpty) ...[
                                      const SizedBox(height: libraryRowLineGap),
                                      Text(
                                        w.subtitle,
                                        maxLines: libraryTileSubtitleLines,
                                        overflow: TextOverflow.ellipsis,
                                        style: w.highlighted
                                            ? theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: palette
                                                        .onPlayingSecondary,
                                                  )
                                            : theme.textTheme.bodySmall,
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
      ),
    );
  }
}

/// A white open book on a dark, slightly see-through disc. Not a control, not
/// read by a screen reader, and a fixed size whatever the text size.
class _TextSymbol extends StatelessWidget {
  const _TextSymbol();

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          key: libraryTileTextSymbolKey,
          width: libraryTileTextSymbolSize,
          height: libraryTileTextSymbolSize,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _textSymbolDisc,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.menu_book,
              size: 20,
              color: Color(0xFFFFFFFF),
              // The disc is fixed, so the glyph must not scale with the text.
              applyTextScaling: false,
            ),
          ),
        ),
      ),
    );
  }
}

/// The line under a cover: a thin progress bar ([fraction] 0 to 1, none when
/// null) with [text] at its end. Without a fraction (a file is missing, a
/// download is due) only the text shows, so no bar says something untrue.
/// With a [highlight] it wears the colours of the highlighted tile, and while
/// that book plays the sound symbol stands before the text.
class LibraryTileStatus extends StatelessWidget {
  const LibraryTileStatus({
    super.key,
    required this.fraction,
    this.text,
    this.highlight,
  });

  final double? fraction;
  final String? text;
  final BookHighlight? highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final highlighted = highlight != null;
    final fraction = this.fraction;
    final style = theme.textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w600,
      color: highlighted ? palette.onPlayingSecondary : palette.textSecondary,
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
                  track: highlighted ? palette.playingTrack : palette.raised,
                  color: highlighted ? palette.onPlaying : palette.accent,
                ),
              ),
            if (fraction != null && text != null)
              const SizedBox(width: GolpoSpacing.md),
            if (highlight == BookHighlight.playing) ...[
              const NowPlayingSymbol(),
              const SizedBox(width: GolpoSpacing.xs),
            ],
            // The text takes the width it needs (up to most of the line) and
            // stands at the end; the bar has all the rest.
            if (text != null)
              if (fraction == null)
                Flexible(child: Text(text, style: style))
              else
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * (highlighted ? 0.5 : 0.6),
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
