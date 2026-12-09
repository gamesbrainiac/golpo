import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlaceholderScreen(
      title: 'Downloads',
      children: [
        Expanded(
          child: EmptyState(
            icon: Icons.download,
            title: 'No downloads yet',
            message: 'Audiobooks you download appear here.',
          ),
        ),
      ],
    );
  }
}
