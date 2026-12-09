import 'package:golpo/shell/placeholder_screen.dart';
import 'package:material_ui/material_ui.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: 'Library',
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text(
            'Your library is empty',
            key: const ValueKey('library-empty-state'),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
      ],
    );
  }
}
