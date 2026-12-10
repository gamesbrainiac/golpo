import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the sort button in the Library header.
const librarySortButtonKey = ValueKey('library-sort-button');

/// Minimum size of a tap target.
const _target = 44.0;

/// What each sort is called in the menu and in the announced label.
String librarySortLabel(LibrarySort sort) => switch (sort) {
  LibrarySort.title => 'Title',
  LibrarySort.author => 'Author',
  LibrarySort.recentlyPlayed => 'Recently played',
  LibrarySort.recentlyAdded => 'Recently added',
  LibrarySort.manual => 'Manual order',
};

/// The Library header's sort control: a menu of the five sorts with the
/// current one checked. A screen reader hears "Sort: Title" (the current sort).
class LibrarySortButton extends ConsumerStatefulWidget {
  const LibrarySortButton({super.key});

  @override
  ConsumerState<LibrarySortButton> createState() => _LibrarySortButtonState();
}

class _LibrarySortButtonState extends ConsumerState<LibrarySortButton> {
  // The choice lives in the library database, which opens only after the
  // first frame (`test/startup_test.dart`); until then the default is shown.
  bool _drawn = false;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _drawn = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final current =
        (_drawn ? ref.watch(librarySortProvider).value : null) ??
        defaultLibrarySort;
    final label = 'Sort: ${librarySortLabel(current)}';
    return PopupMenuButton<LibrarySort>(
      key: librarySortButtonKey,
      tooltip: label,
      constraints: const BoxConstraints(minWidth: _target, minHeight: _target),
      icon: Icon(Icons.sort, semanticLabel: label),
      onSelected: (sort) => ref.read(librarySortProvider.notifier).choose(sort),
      itemBuilder: (_) => [
        for (final sort in LibrarySort.values)
          CheckedPopupMenuItem<LibrarySort>(
            value: sort,
            checked: sort == current,
            height: _target,
            child: Text(librarySortLabel(sort)),
          ),
      ],
    );
  }
}
