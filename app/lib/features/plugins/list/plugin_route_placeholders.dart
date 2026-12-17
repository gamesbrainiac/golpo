import 'package:go_router/go_router.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:material_ui/material_ui.dart';

// Route targets of the Plugins list that later tasks build: the plugin log
// screen (6.9). It replaces its placeholder
// at the same route, so the list's navigation does not change.

/// Placeholder of the log screen of [pluginId] until task 6.9.
class PluginLogPlaceholder extends StatelessWidget {
  const PluginLogPlaceholder({super.key, required this.pluginId});

  final String pluginId;

  @override
  Widget build(BuildContext context) =>
      _Placeholder(title: 'Activity log', detail: pluginId);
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
