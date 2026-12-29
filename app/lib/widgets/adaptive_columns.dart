import 'package:flutter/rendering.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// A scrollable, lazily built list of rows that uses the width it is given.
///
/// One column on a phone in portrait, two in phone landscape and tablet
/// portrait, three on a tablet in landscape, and so on: the number of columns
/// is [ShellLayout.columnsFor] of the width this widget is laid out in, so it
/// follows rotation and window resizing; with large text each column needs
/// more width ([ShellLayout.minColumnWidthFor]).
///
/// A row is as high as its content needs. The rows of one line of columns are
/// given the height of the highest of them (so lines and dividers stay
/// aligned); another line may be lower. Only the lines near the screen are
/// built and measured. The scroll position is kept when the column count
/// changes, because the same scroll view stays in the tree.
///
/// The builder's widgets get a tight height when they share a line with a
/// higher one, and an unbounded one otherwise; they size to their content.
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = ShellLayout.columnsFor(
          constraints.maxWidth,
          textGrowth: growth,
        );
        final lines = (itemCount + columns - 1) ~/ columns;
        return CustomScrollView(
          controller: controller,
          slivers: [
            SliverList.builder(
              itemCount: lines,
              itemBuilder: (context, line) => EqualHeightLine(
                spacing: GolpoSpacing.xxl,
                children: [
                  for (var k = 0; k < columns; k++)
                    line * columns + k < itemCount
                        ? itemBuilder(context, line * columns + k)
                        : const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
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
