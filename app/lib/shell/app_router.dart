import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_detail_screen.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/book_detail/plugin_book_route.dart';
import 'package:golpo/features/companion_text/link/link_text_route.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_route.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/features/library/library_folder_screen.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/library/library_storage_screen.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/features/player/player_transition.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/settings/about/about_section.dart';
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/appearance_section.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';
import 'package:golpo/features/settings/downloads_section.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo/features/settings/overview/settings_panes.dart';
import 'package:golpo/features/settings/overview/settings_section_page.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/search_history_section.dart';
import 'package:golpo/features/settings/settings_home.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo/features/settings/watched_folder_section.dart';
import 'package:golpo/shell/app_shell.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/sub_page_route.dart';
import 'package:golpo_core/golpo_core.dart' show SearchResultVm;
import 'package:material_ui/material_ui.dart';

export 'package:golpo/shell/destinations.dart' show AppRoutes;

/// Builds the app router: a stateful shell with one branch per destination.
///
/// Branch order matches [primaryDestinations]. Each branch has its own
/// navigator key (debug label `<name>Branch`) so later tasks can push routes
/// inside it; route names are `library`, `search`, `downloads`, `settings`.
/// [navigatorKey] is the root navigator's key (`rootNavigatorKeyProvider`).
GoRouter buildRouter({
  String initialLocation = AppRoutes.library,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    navigatorKey: navigatorKey,
    // The iOS Live Activity's tap address (task 3.47) is kept from Flutter by the
    // scene delegate; should one still arrive as a route it lands on Downloads.
    redirect: (context, state) =>
        state.uri.scheme == 'golpo-activity' ? AppRoutes.downloads : null,
    routes: [
      GoRoute(
        path: playerRoutePath,
        name: playerRouteName,
        pageBuilder: (context, state) => playerTransitionPage(
          key: state.pageKey,
          child: const FullScreenPlayer(),
          disableAnimations: MediaQuery.disableAnimationsOf(context),
        ),
      ),
      StatefulShellRoute(
        navigatorContainerBuilder: _tabs,
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          _branch(
            'library',
            AppRoutes.library,
            const LibraryScreen(),
            routes: [
              SubPageRoute(
                path: libraryBookRoutePattern,
                name: libraryBookRouteName,
                builder: (context, state) => LibraryBookDetailScreen(
                  bookId: state.pathParameters['id'] ?? '',
                ),
                routes: [
                  SubPageRoute(
                    path: chapterMatchesRoutePath,
                    name: chapterMatchesRouteName,
                    builder: (context, state) => ChapterMatchesScreen(
                      bookId: state.pathParameters['id'] ?? '',
                    ),
                  ),
                  SubPageRoute(
                    path: linkTextRoutePath,
                    name: linkTextRouteName,
                    builder: (context, state) => LinkTextScreen(
                      bookId: state.pathParameters['id'] ?? '',
                    ),
                  ),
                ],
              ),
              SubPageRoute(
                path: libraryFolderRoutePattern,
                name: 'libraryFolder',
                builder: (context, state) => LibraryFolderScreen(
                  folderId: state.pathParameters['id'] ?? '',
                ),
              ),
              SubPageRoute(
                path: libraryStorageRoutePath,
                name: libraryStorageRouteName,
                builder: (context, state) => const LibraryStorageScreen(),
              ),
            ],
          ),
          _branch(
            'search',
            AppRoutes.search,
            const SearchScreen(),
            routes: [
              SubPageRoute(
                path: pluginBookRoutePattern,
                name: pluginBookRouteName,
                builder: (context, state) {
                  final extra = state.extra;
                  return PluginBookDetailScreen(
                    pluginId: state.pathParameters['pluginId'] ?? '',
                    itemId: state.pathParameters['itemId'] ?? '',
                    result: extra is SearchResultVm ? extra : null,
                  );
                },
              ),
            ],
          ),
          _branch('downloads', AppRoutes.downloads, const DownloadsScreen()),
          _branch(
            'settings',
            AppRoutes.settings,
            const SettingsHome(),
            routes: [
              SettingsSectionRoute(
                path: playbackSettingsRoutePath,
                name: playbackSettingsRouteName,
                builder: (context, state) => const PlaybackSettingsScreen(),
              ),
              SettingsSectionRoute(
                path: unlinkedTextsRoutePath,
                name: unlinkedTextsRouteName,
                builder: (context, state) => const UnlinkedTextsScreen(),
              ),
              _section(SettingsSection.appearance, const AppearanceSection()),
              _section(
                SettingsSection.notifications,
                const NotificationsSection(),
              ),
              _section(
                SettingsSection.listening,
                const ListeningSection(),
                routes: [
                  SubPageRoute(
                    path: listeningAttemptsRoutePath,
                    name: listeningAttemptsRouteName,
                    builder: (context, state) =>
                        const ListeningAttemptsScreen(),
                  ),
                ],
              ),
              _section(
                SettingsSection.downloads,
                const DownloadsSettingsSection(),
              ),
              _section(
                SettingsSection.watchedFolder,
                const WatchedFolderSection(),
              ),
              _section(SettingsSection.backup, const BackupSettingsSection()),
              _section(
                SettingsSection.searchHistory,
                const SearchHistorySection(),
              ),
              _section(SettingsSection.about, const AboutSection()),
              SettingsSectionRoute(
                path: aiServerRoutePath,
                name: aiServerRouteName,
                builder: (context, state) => const AiServerScreen(),
                routes: [
                  SubPageRoute(
                    path: aiSourceAddRoutePath,
                    name: aiSourceAddRouteName,
                    builder: (context, state) => const AiSourceScreen(id: null),
                  ),
                  SubPageRoute(
                    path: aiSourceRoutePattern,
                    name: aiSourceRouteName,
                    builder: (context, state) =>
                        AiSourceScreen(id: state.pathParameters['id']),
                  ),
                ],
              ),
              SettingsSectionRoute(
                path: acquisitionHistoryRoutePath,
                name: acquisitionHistoryRouteName,
                builder: (context, state) => const AcquisitionHistoryScreen(),
              ),
              SettingsSectionRoute(
                path: pluginsRoutePath,
                name: pluginsRouteName,
                builder: (context, state) => const PluginListScreen(),
                routes: [
                  SubPageRoute(
                    path: addPluginRoutePath,
                    name: addPluginRouteName,
                    builder: (context, state) => const AddPluginScreen(),
                  ),
                  SubPageRoute(
                    path: pluginDetailRoutePattern,
                    name: pluginDetailRouteName,
                    builder: (context, state) => PluginDetailScreen(
                      pluginId: state.pathParameters['id'] ?? '',
                    ),
                    routes: [
                      SubPageRoute(
                        path: pluginLogRoutePath,
                        name: pluginLogRouteName,
                        builder: (context, state) => PluginLogScreen(
                          pluginId: state.pathParameters['id'] ?? '',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// The tabs on top of each other, the open one showing, as with
/// `StatefulShellRoute.indexedStack`; Settings has its overview beside it.
Widget _tabs(
  BuildContext context,
  StatefulNavigationShell shell,
  List<Widget> children,
) => IndexedStack(
  index: shell.currentIndex,
  children: [
    for (final (index, child) in children.indexed)
      Offstage(
        offstage: index != shell.currentIndex,
        child: TickerMode(
          enabled: index == shell.currentIndex,
          child: primaryDestinations[index].path == AppRoutes.settings
              ? SettingsPanes(child: child)
              : child,
        ),
      ),
  ],
);

/// The page of a [section] of Settings that is not a screen of its own.
SettingsSectionRoute _section(
  SettingsSection section,
  Widget child, {
  List<RouteBase> routes = const [],
}) => SettingsSectionRoute(
  path: section.path,
  name: section.routeName,
  builder: (context, state) =>
      SettingsSectionPage(section: section, child: child),
  routes: routes,
);

StatefulShellBranch _branch(
  String name,
  String path,
  Widget screen, {
  List<RouteBase> routes = const [],
}) {
  return StatefulShellBranch(
    navigatorKey: GlobalKey<NavigatorState>(debugLabel: '${name}Branch'),
    routes: [
      GoRoute(
        path: path,
        name: name,
        pageBuilder: (context, state) =>
            NoTransitionPage<void>(key: state.pageKey, child: screen),
        routes: routes,
      ),
    ],
  );
}
