import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/adaptive_columns.dart';
import 'package:golpo/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

/// Test seam: how many placeholder rows the Library tab lists.
///
/// Zero (the default) shows the empty placeholder. Only tests set it, to get a
/// scrollable list before the real library list exists. The library change
/// replaces this provider and the row list in [LibraryScreen] with real data.
class DebugLibraryRowCount extends Notifier<int> {
  @override
  int build() => 0;

  /// Sets the row count.
  void setCount(int count) => state = count;
}

final debugLibraryRowCountProvider =
    NotifierProvider<DebugLibraryRowCount, int>(DebugLibraryRowCount.new);

/// Key of the scrollable list shown when [debugLibraryRowCountProvider] > 0.
const libraryListKey = ValueKey('library-list');

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(debugLibraryRowCountProvider);
    return PlaceholderScreen(
      title: 'Library',
      children: [
        if (rows == 0)
          Expanded(
            child: EmptyState(
              key: const ValueKey('library-empty-state'),
              icon: Icons.library_books,
              title: 'Your library is empty',
              message: 'Add audiobooks from your device to start listening.',
              actionLabel: 'Import audiobooks',
              // Importing arrives with the library change; no action yet.
              onAction: () {},
            ),
          )
        else
          Expanded(
            child: AdaptiveColumnList(
              key: libraryListKey,
              itemCount: rows,
              itemBuilder: (context, i) =>
                  ListTile(title: Text('Placeholder row $i')),
            ),
          ),
      ],
    );
  }
}
