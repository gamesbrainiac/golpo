import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// A scrollable list of fixed-height rows that uses the width it is given.
///
/// One column on a phone in portrait, two in phone landscape and tablet
/// portrait, three on a tablet in landscape, and so on: the number of columns
/// is [ShellLayout.columnsFor] of the width this widget is laid out in, so it
/// follows rotation and window resizing. Rows keep [rowHeight], grown with the
/// text scale so large text is not clipped. The scroll position is kept when
/// the column count changes, because the same [GridView] stays in the tree.
class AdaptiveColumnList extends StatelessWidget {
  const AdaptiveColumnList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.rowHeight = GolpoSizes.listRowHeight,
    this.controller,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Height of a row at the default text scale.
  final double rowHeight;

  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.textScalerOf(context).scale(rowHeight);
    return LayoutBuilder(
      builder: (context, constraints) {
        return GridView.builder(
          controller: controller,
          itemCount: itemCount,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: ShellLayout.columnsFor(constraints.maxWidth),
            mainAxisExtent: height < rowHeight ? rowHeight : height,
            crossAxisSpacing: GolpoSpacing.xxl,
          ),
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}
