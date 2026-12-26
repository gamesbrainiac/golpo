import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// A scrollable list of fixed-height rows that uses the width it is given.
///
/// One column on a phone in portrait, two in phone landscape and tablet
/// portrait, three on a tablet in landscape, and so on: the number of columns
/// is [ShellLayout.columnsFor] of the width this widget is laid out in, so it
/// follows rotation and window resizing; with large text each column needs
/// more width ([ShellLayout.minColumnWidthFor]). Rows keep [rowHeight], grown
/// with the text scale and, when given, to [contentHeight]. The scroll position is kept when
/// the column count changes, because the same [GridView] stays in the tree.
class AdaptiveColumnList extends StatelessWidget {
  const AdaptiveColumnList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.rowHeight = GolpoSizes.listRowHeight,
    this.contentHeight,
    this.controller,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Height of a row at the default text scale.
  final double rowHeight;

  /// The height the row's own content needs at the current text scale, when
  /// that is more than [rowHeight] grown by the scale. Android scales large
  /// sizes (a 76 point row) much less than small ones (the text in it), so the
  /// row's height has to come from its text, not from scaling [rowHeight].
  ///
  /// It is given the width one column has, which a row's own layout may need
  /// (a title that has no room moves the status under it).
  final double Function(BuildContext context, double columnWidth)?
  contentHeight;

  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final scaled = scaler.scale(rowHeight);
    final growth = ShellLayout.textGrowthOf(scaler);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = ShellLayout.columnsFor(
          constraints.maxWidth,
          textGrowth: growth,
        );
        var height = scaled;
        final content = contentHeight?.call(
          context,
          (constraints.maxWidth - GolpoSpacing.xxl * (columns - 1)) / columns,
        );
        if (content != null && content > height) height = content;
        return GridView.builder(
          controller: controller,
          itemCount: itemCount,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: height < rowHeight ? rowHeight : height,
            crossAxisSpacing: GolpoSpacing.xxl,
          ),
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}
