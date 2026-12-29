import 'package:flutter/rendering.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The space between two tiles of a line.
const shelfColumnGap = 20.0;

/// The space between two lines of tiles.
const shelfLineGap = 24.0;

/// How far the coloured background of a tile reaches beyond the tile on every
/// side. Less than half of the gaps, so it never touches the next tile, and
/// less than the screen's padding, so it stays on the screen.
const shelfTileBleed = 10.0;

/// The widest a tile is meant to be at the default text size.
const shelfTileMaxWidth = 230.0;

/// The narrowest a tile is made to fit more across a short window.
const shelfTileMinWidth = 150.0;

/// The room beside a tile's title that the menu button takes.
const shelfMenuWidth = 48.0;

/// How many columns a shelf [width] wide holds: tiles of at most
/// [shelfTileMaxWidth] (grown a little with large text, [textGrowth]), so two
/// on a phone in portrait, five on a tablet in landscape; fewer where a tile
/// would leave less than [minTitleRoom] beside the menu for its title, down to
/// one.
///
/// In a short window ([viewportHeight], where a square cover as wide as a
/// tile must leave room for the line under it) tiles are narrower, at least
/// [shelfTileMinWidth], so more of them fit across.
int shelfColumnsFor(
  double width, {
  double textGrowth = 1,
  double minTitleRoom = 0,
  double viewportHeight = double.infinity,
}) {
  var maxTile = shelfTileMaxWidth * (1 + (textGrowth - 1) * 0.35);
  final shortTile = viewportHeight * 0.6;
  if (shortTile < maxTile) {
    maxTile = shortTile < shelfTileMinWidth ? shelfTileMinWidth : shortTile;
  }
  var columns = ((width + shelfColumnGap) / (maxTile + shelfColumnGap)).ceil();
  if (columns < 1) columns = 1;
  while (columns > 1) {
    final tile = (width - shelfColumnGap * (columns - 1)) / columns;
    if (tile - shelfMenuWidth >= minTitleRoom) break;
    columns--;
  }
  return columns;
}

/// A scrollable, lazily built shelf of tiles that uses the width it is given.
///
/// The number of columns follows [shelfColumnsFor] of the width this widget is
/// laid out in, so it follows rotation and window resizing. A tile is as high
/// as its content needs; the tiles of one line are given the height of the
/// highest of them (so lines stay aligned), another line may be lower. Only
/// the lines near the screen are built and measured. The scroll position is
/// kept when the column count changes, because the same scroll view stays in
/// the tree.
///
/// The builder's widgets get a tight height when they share a line with a
/// higher one, and an unbounded one otherwise; they size to their content.
/// A tile may paint [shelfTileBleed] beyond its sides: the shelf cuts what
/// scrolls out above and below, not that.
class AdaptiveColumnList extends StatelessWidget {
  const AdaptiveColumnList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.controller,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final growth = ShellLayout.textGrowthOf(MediaQuery.textScalerOf(context));
    final titleStyle = Theme.of(context).textTheme.titleSmall;
    // Room for six characters of a title: a tile gives its title at least
    // that, or the shelf has fewer columns.
    final titleRoom = textWidthOf(context, 'abcdef', titleStyle);
    return LayoutBuilder(
      builder: (context, constraints) {
        // The screen pads the list like its heading; the shelf adds none.
        final width = constraints.maxWidth;
        final columns = shelfColumnsFor(
          width,
          textGrowth: growth,
          minTitleRoom: titleRoom,
          // What the mini player covers does not count.
          viewportHeight:
              constraints.maxHeight - MediaQuery.paddingOf(context).bottom,
        );
        final lines = (itemCount + columns - 1) ~/ columns;
        return ClipRect(
          clipper: const _ShelfClipper(),
          child: CoveredScrollView(
            clipBehavior: Clip.none,
            controller: controller,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.only(
                  // Room for the background of a tile in the first line.
                  top: GolpoSpacing.lg,
                  bottom: GolpoSpacing.xxl,
                ),
                sliver: SliverList.builder(
                  itemCount: lines,
                  itemBuilder: (context, line) => Padding(
                    padding: EdgeInsets.only(
                      bottom: line == lines - 1 ? 0 : shelfLineGap,
                    ),
                    child: EqualHeightLine(
                      spacing: shelfColumnGap,
                      children: [
                        for (var k = 0; k < columns; k++)
                          line * columns + k < itemCount
                              ? itemBuilder(context, line * columns + k)
                              : const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The shelf's own rectangle, wider by [shelfTileBleed] at the sides.
class _ShelfClipper extends CustomClipper<Rect> {
  const _ShelfClipper();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    -shelfTileBleed,
    0,
    size.width + shelfTileBleed,
    size.height,
  );

  @override
  bool shouldReclip(_ShelfClipper oldClipper) => false;
}

/// Children side by side in equal widths, each as high as the highest of
/// them: every child is laid out once with its natural height, then again
/// with the height of the highest.
class EqualHeightLine extends MultiChildRenderObjectWidget {
  const EqualHeightLine({
    super.key,
    required this.spacing,
    required super.children,
  });

  final double spacing;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeightLine(spacing);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderEqualHeightLine).spacing = spacing;
  }
}

class _LineParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualHeightLine extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _LineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _LineParentData> {
  _RenderEqualHeightLine(this._spacing);

  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LineParentData) {
      child.parentData = _LineParentData();
    }
  }

  double _cellWidth(BoxConstraints constraints) {
    final n = childCount;
    if (n == 0) return 0;
    return (constraints.maxWidth - _spacing * (n - 1)) / n;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = _cellWidth(constraints);
    final cell = BoxConstraints(minWidth: width, maxWidth: width);
    var height = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      final h = c.getDryLayout(cell).height;
      if (h > height) height = h;
    }
    return constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void performLayout() {
    final width = _cellWidth(constraints);
    final natural = BoxConstraints(minWidth: width, maxWidth: width);
    var height = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      c.layout(natural, parentUsesSize: true);
      if (c.size.height > height) height = c.size.height;
    }
    var x = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      if (c.size.height != height) {
        c.layout(
          BoxConstraints.tightFor(width: width, height: height),
          parentUsesSize: true,
        );
      }
      (c.parentData! as _LineParentData).offset = Offset(x, 0);
      x += width + _spacing;
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
