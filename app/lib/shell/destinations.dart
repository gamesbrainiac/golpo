import 'package:material_ui/material_ui.dart';

/// Key of the tap target of the destination labelled [label], in the bottom
/// bar and in the rail.
Key navItemKey(String label) => ValueKey('nav-item-$label');

/// Key of the selected-state indicator of the destination labelled [label], in
/// the bottom bar and in the rail.
Key navIndicatorKey(String label) => ValueKey('nav-indicator-$label');

/// Route paths of the four primary destinations.
abstract final class AppRoutes {
  static const library = '/library';
  static const search = '/search';
  static const downloads = '/downloads';
  static const settings = '/settings';

  /// The library storage view, a page of the Library branch.
  static const libraryStorage = '/library/storage';
}

/// One primary destination: its label, icons and route path.
///
/// The order of [primaryDestinations] is the order of the shell branches.
class PrimaryDestination {
  const PrimaryDestination({
    required this.label,
    required this.path,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final String path;
  final IconData icon;
  final IconData selectedIcon;
}

const primaryDestinations = <PrimaryDestination>[
  PrimaryDestination(
    label: 'Library',
    path: AppRoutes.library,
    icon: Icons.library_books_outlined,
    selectedIcon: Icons.library_books,
  ),
  PrimaryDestination(
    label: 'Search',
    path: AppRoutes.search,
    icon: Icons.search,
    selectedIcon: Icons.search,
  ),
  PrimaryDestination(
    label: 'Downloads',
    path: AppRoutes.downloads,
    icon: Icons.download_outlined,
    selectedIcon: Icons.download,
  ),
  PrimaryDestination(
    label: 'Settings',
    path: AppRoutes.settings,
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings,
  ),
];
