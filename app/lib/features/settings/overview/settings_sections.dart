/// The sections of Settings (settings-overview design D1 and D4): their order,
/// groups, names and icons, and the page of each. The overview and the router
/// read the same list.
library;

import 'package:golpo/features/downloads/network_settings_text.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/backup/backup_text.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo/features/settings/notifications_text.dart';
import 'package:golpo/features/settings/search_history_text.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo/features/settings/watched_folder_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

/// The groups of the overview, in its order.
enum SettingsGroup {
  general('General'),
  texts('Text and summaries'),
  gettingBooks('Getting books'),
  yourData('Your data');

  const SettingsGroup(this.title);

  final String title;

  /// Its sections, in their order.
  Iterable<SettingsSection> get sections =>
      SettingsSection.values.where((section) => section.group == this);
}

/// A section of Settings: one row of the overview and the page it opens.
enum SettingsSection {
  appearance(
    SettingsGroup.general,
    'Appearance',
    Icons.palette_outlined,
    'appearance',
  ),
  playback(
    SettingsGroup.general,
    'Playback',
    Icons.play_circle_outline,
    playbackSettingsRoutePath,
    playbackSettingsRowKey,
  ),
  notifications(
    SettingsGroup.general,
    notificationsHeading,
    Icons.notifications_none,
    'notifications',
  ),
  listening(
    SettingsGroup.texts,
    listeningHeading,
    Icons.hearing,
    listeningRoutePath,
  ),
  aiSummaries(
    SettingsGroup.texts,
    aiServerTitle,
    Icons.auto_awesome_outlined,
    aiServerRoutePath,
    aiServerRowKey,
  ),
  unlinkedTexts(
    SettingsGroup.texts,
    unlinkedTextsRowLabel,
    Icons.menu_book_outlined,
    unlinkedTextsRoutePath,
    unlinkedTextsRowKey,
  ),
  downloads(
    SettingsGroup.gettingBooks,
    downloadsSettingsHeading,
    Icons.download_outlined,
    'downloads',
  ),
  watchedFolder(
    SettingsGroup.gettingBooks,
    watchedFolderHeading,
    Icons.folder_outlined,
    'watched-folder',
  ),
  plugins(
    SettingsGroup.gettingBooks,
    'Plugins',
    Icons.extension_outlined,
    pluginsRoutePath,
    pluginsRowKey,
  ),
  backup(SettingsGroup.yourData, backupHeading, Icons.save_outlined, 'backup'),
  searchHistory(
    SettingsGroup.yourData,
    searchHistoryHeading,
    Icons.history,
    'search-history',
  ),
  acquisitionHistory(
    SettingsGroup.yourData,
    acquisitionHeading,
    Icons.receipt_long_outlined,
    acquisitionHistoryRoutePath,
    acquisitionHistoryRowKey,
  ),
  about(SettingsGroup.yourData, 'About', Icons.info_outline, 'about');

  const SettingsSection(
    this.group,
    this.title,
    this.icon,
    this.path, [
    this._rowKey,
  ]);

  final SettingsGroup group;

  /// The name of the row and the heading of the page.
  final String title;

  /// No other section has it.
  final IconData icon;

  /// The route of the page, below the Settings tab.
  final String path;
  final Key? _rowKey;

  /// Where the page is.
  String get location => '${AppRoutes.settings}/$path';

  /// The name of the route of a page that is only a section
  /// (`SettingsSectionPage`); the others have names of their own.
  String get routeName => 'settings-$path';

  /// Key of the row in the overview, for tests.
  Key get rowKey => _rowKey ?? ValueKey('settings-row-$path');
}
