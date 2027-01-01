import 'package:golpo/shell/golpo_navigation_rail.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Window size rules shared by the shell and the list screens.
///
/// The one place that decides how the shell and lists adapt to the window.
/// Everything is based on the window size from [MediaQuery], so rotation,
/// tablets and Android multi-window resizing all follow the same rules.
abstract final class ShellLayout {
  /// Windows at least this wide (logical pixels) always use the rail, even in
  /// portrait. Matches the Material 3 "expanded" window class.
  static const double wideWindowWidth = 840;

  /// The smallest width of one column of a multi-column list.
  static const double minColumnWidth = 280;

  /// The most columns a list uses, however wide the window is.
  static const int maxColumns = 4;

  /// Whether a window of [size] shows the leading navigation rail instead of
  /// the bottom bar.
  ///
  /// The rail is used when the window is landscape (wider than it is tall) or
  /// at least [wideWindowWidth] wide; otherwise the bottom bar is used.
  ///
  /// - Phone portrait (390x844): bar.
  /// - Phone landscape (844x390): rail.
  /// - Tablet landscape (1280x800): rail.
  /// - Tablet portrait (800x1280): bar. It is portrait and under 840 wide, and
  ///   a bar keeps the full width for the two-column list.
  /// - A narrow multi-window pane (taller than wide): bar.
  static bool useRail(Size size) =>
      isLandscape(size) || size.width >= wideWindowWidth;

  /// The width the screens have between the system's insets, and beside the
  /// rail when the window shows it.
  static double contentWidth(MediaQueryData media) =>
      media.size.width -
      media.padding.horizontal -
      (useRail(media.size)
          ? GolpoNavigationRail.widthFor(media.textScaler) +
                GolpoNavigationRail.borderWidth
          : 0);

  /// Whether a window of [size] is landscape (wider than it is tall). The
  /// full-screen player uses it to put the cover left and the controls right.
  static bool isLandscape(Size size) => size.width > size.height;

  /// The number of columns of a list laid out in [availableWidth].
  ///
  /// As many columns of at least [minColumnWidth] (separated by [gap]) as fit,
  /// between one and [maxColumns]. With the shell's 16 point screen padding:
  /// phone portrait 1, phone landscape 2 (also with a notch on both sides),
  /// tablet portrait 2, tablet landscape (1280 wide) 3.
  ///
  /// [textGrowth] is how much larger the text is than at the default size
  /// ([textGrowthOf]); a column then needs [minColumnWidthFor] that growth, so
  /// a title does not shrink to a few letters beside empty room.
  static int columnsFor(
    double availableWidth, {
    double gap = GolpoSpacing.xxl,
    double textGrowth = 1,
  }) {
    final min = minColumnWidthFor(textGrowth);
    final fit = ((availableWidth + gap) / (min + gap)).floor();
    return fit.clamp(1, maxColumns);
  }

  /// How much larger body text is than at the default size under [scaler]:
  /// 1 at the default size and below. Measured on a 14 point size, because

  static double textGrowthOf(TextScaler scaler) {
    final growth = scaler.scale(14) / 14;
    return growth < 1 ? 1 : growth;
  }

  /// The narrowest column of a list at [textGrowth]: [minColumnWidth] at the
  /// default size, then wide enough for about 20 characters of a row title
  /// next to the cover, the progress and the menu button (the cover, padding
  /// and menu do not grow with the text, the title and progress do).
  static double minColumnWidthFor(double textGrowth) {
    if (textGrowth <= 1) return minColumnWidth;
    final forTitle = 164 + 210 * textGrowth;
    final eased = minColumnWidth + 523 * (textGrowth - 1);
    return forTitle < eased ? forTitle : eased;
  }
}
