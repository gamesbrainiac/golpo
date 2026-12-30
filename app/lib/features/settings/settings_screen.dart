import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/settings/about/about_section.dart';
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';
import 'package:golpo/features/settings/downloads_section.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo/features/settings/search_history_section.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo/features/settings/watched_folder_section.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings tab: a list of sections, Appearance first.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: 'Settings',
      children: [
        Expanded(
          child: CoveredListView(
            children: const [
              AppearanceSection(),
              PlaybackSettingsSection(),
              DownloadsSettingsSection(),
              UnlinkedTextsSettingsRow(),
              ListeningSection(),
              AiServerSettingsRow(),
              WatchedFolderSection(),
              NotificationsSection(),
              BackupSettingsSection(),
              SearchHistorySection(),
              PluginsSettingsSection(),
              AcquisitionHistorySettingsSection(),
              AboutSection(),
            ],
          ),
        ),
      ],
    );
  }
}

/// The Appearance section: the theme mode choice.
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  static const _options = [
    (ThemeMode.system, 'System'),
    (ThemeMode.dark, 'Dark'),
    (ThemeMode.light, 'Light'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeModeProvider);
    final notifier = ref.read(themeModeProvider.notifier);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text('Appearance', style: theme.textTheme.titleMedium),
          ),
        ),
        Text('Theme', style: theme.textTheme.bodySmall),
        for (final (mode, label) in _options)
          Semantics(
            button: true,
            inMutuallyExclusiveGroup: true,
            selected: mode == current,
            label: 'Theme: $label',
            excludeSemantics: true,
            onTap: () => notifier.select(mode),
            child: InkWell(
              key: ValueKey('theme-option-${mode.name}'),
              onTap: () => notifier.select(mode),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(child: Text(label)),
                    if (mode == current) const Icon(Icons.check),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
