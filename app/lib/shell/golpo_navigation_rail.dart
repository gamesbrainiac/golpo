import 'package:flutter/semantics.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The leading navigation rail with the four primary destinations.
///
/// Used in landscape and on wide windows (see `ShellLayout`). It has the same
/// destinations, order and selection semantics as the bottom bar; the selected
/// destination is shown by the accent colour, a filled icon and a short amber
/// bar on its leading edge, so selection never relies on colour alone.
///
/// The rail background extends under the leading display cutout and the top
/// and bottom system insets while its items are inset, so nothing interactive
/// sits under a system inset. At large text scales the rail grows wider and
/// its items taller; it scrolls if the window is too short for all of them.
class GolpoNavigationRail extends StatelessWidget {
  const GolpoNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  /// The line between the rail and the screen, beside [widthFor].
  static const double borderWidth = 1;

  /// Height of one destination at the default text scale.
  static const double itemHeight = 88;

  /// The rail width (without insets) at the given text scale: the base width
  /// grows by half of the extra text scale so a long label such as
  /// "Downloads" still fits at 200%.
  static double widthFor(TextScaler scaler) {
    final scale = scaler.scale(11) / 11;
    return GolpoSizes.navRailWidth * (1 + (scale - 1).clamp(0, 2) * 0.5);
  }

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<GolpoPalette>()!;
    final padding = MediaQuery.paddingOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final leadingInset = rtl ? padding.right : padding.left;
    final width = widthFor(MediaQuery.textScalerOf(context));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.navBackground,
        border: BorderDirectional(end: BorderSide(color: p.navBorder)),
      ),
      child: SizedBox(
        width: width + leadingInset + borderWidth,
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.only(
            start: leadingInset,
            top: padding.top,
            bottom: padding.bottom,
          ),
          // The tab bar group sits inside the scroll view so the destinations
          // are its only children.
          child: Semantics(
            container: true,
            role: SemanticsRole.tabBar,
            label: 'Main navigation',
            explicitChildNodes: true,
            child: Column(
              children: [
                for (var i = 0; i < primaryDestinations.length; i++)
                  _Item(
                    destination: primaryDestinations[i],
                    selected: i == selectedIndex,
                    onTap: () => onDestinationSelected(i),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final PrimaryDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = theme.extension<GolpoPalette>()!;
    final color = selected ? p.accent : p.muted;
    final label = theme.textTheme.labelSmall!.copyWith(
      color: color,
      fontWeight: FontWeight.w600,
    );
    return Semantics(
      role: SemanticsRole.tab,
      label: destination.label,
      selected: selected,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: ConstrainedBox(
        key: navItemKey(destination.label),
        constraints: const BoxConstraints(
          minWidth: GolpoSizes.minTapTarget,
          minHeight: GolpoNavigationRail.itemHeight,
        ),
        child: InkResponse(
          onTap: onTap,
          containedInkWell: true,
          highlightShape: BoxShape.rectangle,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (selected)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    key: navIndicatorKey(destination.label),
                    width: 3,
                    height: 28,
                    decoration: BoxDecoration(
                      color: p.accent,
                      borderRadius: const BorderRadiusDirectional.horizontal(
                        end: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: GolpoSpacing.xs,
                  vertical: GolpoSpacing.md,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      selected ? destination.selectedIcon : destination.icon,
                      size: 22,
                      color: color,
                    ),
                    const SizedBox(height: GolpoSpacing.xs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(destination.label, style: label, maxLines: 1),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
