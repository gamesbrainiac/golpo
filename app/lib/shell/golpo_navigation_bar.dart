import 'package:flutter/semantics.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The bottom navigation bar with the four primary destinations.
///
/// The selected destination is shown by the accent colour, a filled icon and a
/// short amber bar along the top edge of its item, so selection never relies on
/// colour alone. Each item is at least [GolpoSizes.minTapTarget] square and is
/// exposed to screen readers as a selected-aware tab.
class GolpoNavigationBar extends StatelessWidget {
  const GolpoNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  /// Key of the selected-state indicator of the destination labelled [label].
  static Key indicatorKey(String label) => navIndicatorKey(label);

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<GolpoPalette>()!;
    final inset = MediaQuery.paddingOf(context);
    return Semantics(
      container: true,
      role: SemanticsRole.tabBar,
      label: 'Main navigation',
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.navBackground,
          border: Border(top: BorderSide(color: p.navBorder)),
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: inset.left,
            right: inset.right,
            bottom: inset.bottom,
          ),
          child: SizedBox(
            height: GolpoSizes.navBarHeight,
            child: Row(
              children: [
                for (var i = 0; i < primaryDestinations.length; i++)
                  Expanded(
                    child: _Item(
                      destination: primaryDestinations[i],
                      selected: i == selectedIndex,
                      onTap: () => onDestinationSelected(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The most the bottom bar's labels scale with the system text size.
const double _maxLabelScale = 1.3;

/// The height of an item at a larger than default text size.
const double _largeTextTargetHeight = 48;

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
        constraints: BoxConstraints(
          minWidth: GolpoSizes.minTapTarget,
          // With the label held to 1.3 times the item is shorter than at
          // 2.0 and Android's guideline asks 48 of a target.
          minHeight:
              ShellLayout.textGrowthOf(MediaQuery.textScalerOf(context)) > 1
              ? _largeTextTargetHeight
              : GolpoSizes.minTapTarget,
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
                  alignment: Alignment.topCenter,
                  child: Container(
                    key: GolpoNavigationBar.indicatorKey(destination.label),
                    width: 28,
                    height: 3,
                    decoration: BoxDecoration(
                      color: p.accent,
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 22,
                    color: color,
                  ),
                  const SizedBox(height: 4),
                  // Like Material's own navigation bar, the label grows to 1.3
                  // times and no further: four items 90 points wide cannot
                  // hold "Downloads" at Android's 2.0 without it touching
                  // "Settings". A screen reader still says the full label.
                  // A long label still shrinks to fit, it is never clipped.
                  Flexible(
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: _maxLabelScale,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          destination.label,
                          style: label,
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
