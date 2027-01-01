import 'package:golpo/features/settings/appearance_section.dart';
import 'package:golpo/features/settings/overview/settings_panes.dart';
import 'package:golpo/features/settings/overview/settings_section_page.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

/// The first page of the Settings tab: the overview, or beside it the page
/// that is open without a choice (settings-overview design D5).
class SettingsHome extends StatelessWidget {
  const SettingsHome({super.key});

  @override
  Widget build(BuildContext context) => SettingsPanes.isBeside(context)
      ? const SettingsSectionPage(
          section: SettingsSection.appearance,
          child: AppearanceSection(),
        )
      : const SettingsScreen();
}
