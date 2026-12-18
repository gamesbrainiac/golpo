import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_search.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the search text field.
const librarySearchFieldKey = ValueKey('library-search-field');

/// Key of the clear button; shown only while the field has text.
const librarySearchClearKey = ValueKey('library-search-clear');

/// Key of the header button that opens and closes the search field.
const librarySearchButtonKey = ValueKey('library-search-button');

/// Minimum size of a tap target.
const _target = 44.0;

/// The search field at the top of a Library level. It searches the whole
/// library (titles, authors and folder names, ignoring case and diacritics)
/// as the user types, and its clear button restores the level underneath.
class LibrarySearchField extends ConsumerStatefulWidget {
  const LibrarySearchField({super.key, this.parentId});

  /// The level the field belongs to; keys its query state.
  final String? parentId;

  @override
  ConsumerState<LibrarySearchField> createState() => _LibrarySearchFieldState();
}

class _LibrarySearchFieldState extends ConsumerState<LibrarySearchField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = librarySearchQueryProvider(widget.parentId);
    // The query is the truth; keep the text in step when it is cleared
    // elsewhere.
    ref.listen(provider, (_, next) {
      if (_controller.text != next) _controller.text = next;
    });
    final query = ref.watch(provider);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _target),
        child: TextField(
          key: librarySearchFieldKey,
          autofocus: true,
          controller: _controller,
          textInputAction: TextInputAction.search,
          onChanged: ref.read(provider.notifier).set,
          decoration: InputDecoration(
            labelText: 'Search library',
            hintText: 'Titles, authors and folders',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    key: librarySearchClearKey,
                    tooltip: 'Clear search',
                    constraints: const BoxConstraints(
                      minWidth: _target,
                      minHeight: _target,
                    ),
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      ref.read(provider.notifier).clear();
                      _controller.clear();
                    },
                  ),
            border: const OutlineInputBorder(),
          ),
        ),
      ),
    );
  }
}

/// The header button that opens the search field of a level, and closes it
/// (dropping the query) when it is open.
class LibrarySearchButton extends ConsumerWidget {
  const LibrarySearchButton({super.key, this.parentId});

  final String? parentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(librarySearchOpenProvider(parentId));
    final notifier = ref.read(librarySearchOpenProvider(parentId).notifier);
    final label = open ? 'Close search' : 'Search library';
    return IconButton(
      key: librarySearchButtonKey,
      tooltip: label,
      constraints: const BoxConstraints(minWidth: _target, minHeight: _target),
      icon: Icon(open ? Icons.search_off : Icons.search, semanticLabel: label),
      onPressed: open ? notifier.close : notifier.open,
    );
  }
}
