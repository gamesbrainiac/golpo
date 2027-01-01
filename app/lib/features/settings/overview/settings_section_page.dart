import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/overview/settings_panes.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the back button of a section's page, for tests.
const settingsSectionBackKey = ValueKey('settings-section-back');

/// The page of a section of Settings that has no screen of its own: [child],
/// its explanations and controls, under its name.
class SettingsSectionPage extends StatelessWidget {
  const SettingsSectionPage({
    required this.section,
    required this.child,
    super.key,
  });

  final SettingsSection section;
  final Widget child;

  @override
  Widget build(BuildContext context) => PlaceholderScreen(
    title: section.title,
    leading: SettingsPanes.back(
      context,
      IconButton(
        key: settingsSectionBackKey,
        tooltip: 'Back',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: const Icon(Icons.arrow_back),
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(AppRoutes.settings),
      ),
    ),
    children: [
      Expanded(
        child: CoveredScrollView.box(
          child: Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: child,
          ),
        ),
      ),
    ],
  );
}
