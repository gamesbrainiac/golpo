import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlaceholderScreen(
      title: 'Settings',
      children: [
        Expanded(
          child: EmptyState(
            icon: Icons.settings,
            title: 'Settings',
            message: 'Settings will appear here.',
          ),
        ),
      ],
    );
  }
}
