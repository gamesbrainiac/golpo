import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlaceholderScreen(
      title: 'Search',
      children: [
        Expanded(
          child: EmptyState(
            icon: Icons.search,
            title: 'Search for audiobooks',
            message: 'Search across your sources once a plugin is set up.',
          ),
        ),
      ],
    );
  }
}
