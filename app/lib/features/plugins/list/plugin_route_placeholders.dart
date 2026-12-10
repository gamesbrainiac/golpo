import 'package:go_router/go_router.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:material_ui/material_ui.dart';

// Route targets of the Plugins list that later tasks build: the plugin detail
// screen (6.4) and the Add plugin screen (6.6). Each replaces its placeholder
// at the same route, so the list's navigation does not change.

/// Placeholder of the detail screen of [pluginId] until task 6.4.
class PluginDetailPlaceholder extends StatelessWidget {
  const PluginDetailPlaceholder({super.key, required this.pluginId});

  final String pluginId;

  @override
  Widget build(BuildContext context) =>
      _Placeholder(title: 'Plugin', detail: pluginId);
}

/// Placeholder of the Add plugin screen until task 6.6.
class AddPluginPlaceholder extends StatelessWidget {
  const AddPluginPlaceholder({super.key});

  @override
  Widget build(BuildContext context) => const _Placeholder(title: 'Add plugin');
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title, this.detail});

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: title,
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.pop(),
      ),
      children: [if (detail != null) Text(detail!)],
    );
  }
}
