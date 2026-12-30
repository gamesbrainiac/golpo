import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/selection/selection_state.dart';
import 'package:golpo/features/library/widgets/library_filter_button.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the sort button in the Library header.
const librarySortButtonKey = ValueKey('library-sort-button');

/// Minimum size of a tap target.
const _target = 44.0;

/// Key of the "Select items" entry of the menu (starts selection mode).
const librarySelectEntryKey = ValueKey('library-select-entry');

const _selectChoice = 'select-items';

/// Key of the "Find missing details" entry of the menu (for every book of the
/// level and the folders in it).
const libraryFindDetailsEntryKey = ValueKey('library-find-details-entry');

const _findDetailsChoice = 'find-details';

/// What each sort is called in the menu and in the announced label.
String librarySortLabel(LibrarySort sort) => switch (sort) {
  LibrarySort.title => 'Title',
  LibrarySort.author => 'Author',
  LibrarySort.recentlyPlayed => 'Recently played',
  LibrarySort.recentlyAdded => 'Recently added',
  LibrarySort.manual => 'Manual order',
};

/// The Library header's sort and filter control: one menu holding the five
/// sorts, then the four listening-status filters, each group with the current
/// choice checked. One button keeps the header narrow enough for large text
/// on small phones. A screen reader hears "Sort: Title" (the current sort);
/// the icon is tinted while a filter is active and the filter group's
/// checked entry announces the filter.
class LibrarySortButton extends ConsumerStatefulWidget {
  const LibrarySortButton({super.key, this.parentId});

  /// The level the "Select items" entry starts selection mode on.
  final String? parentId;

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
    final filter =
        (_drawn ? ref.watch(libraryFilterProvider).value : null) ??
        defaultLibraryFilter;
    final filtered = filter != LibraryStatusFilter.all;
    return PopupMenuButton<Object>(
      key: librarySortButtonKey,
      tooltip: filtered
          ? '$label, filter ${libraryFilterLabel(filter)}'
          : label,
      constraints: const BoxConstraints(minWidth: _target, minHeight: _target),
      icon: Icon(
        Icons.sort,
        semanticLabel: label,
        color: filtered ? Theme.of(context).colorScheme.primary : null,
      ),
      onSelected: (choice) {
        if (choice is LibrarySort) {
          ref.read(librarySortProvider.notifier).choose(choice);
        } else if (choice is LibraryStatusFilter) {
          ref.read(libraryFilterProvider.notifier).choose(choice);
        } else if (choice == _selectChoice) {
          ref.read(librarySelectionProvider(widget.parentId).notifier).start();
          announceSelection(
            context,
            '$selectionModeOnText, ${selectionCountText(0)}',
          );
        } else if (choice == _findDetailsChoice) {
          unawaited(findMissingDetailsIn(context, ref, widget.parentId));
        }
      },
      itemBuilder: (_) => [
        for (final sort in LibrarySort.values)
          CheckedPopupMenuItem<Object>(
            value: sort,
            checked: sort == current,
            height: _target,
            // Both groups are read with the name of the group, so the filter's
            // "All" is not mistaken for a sort.
            child: Text(
              librarySortLabel(sort),
              semanticsLabel: 'Sort by ${librarySortLabel(sort)}',
            ),
          ),
        const PopupMenuDivider(),
        for (final option in LibraryStatusFilter.values)
          CheckedPopupMenuItem<Object>(
            value: option,
            checked: option == filter,
            height: _target,
            child: Text(
              libraryFilterLabel(option),
              semanticsLabel: 'Filter: ${libraryFilterLabel(option)}',
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<Object>(
          key: librarySelectEntryKey,
          value: _selectChoice,
          height: _target,
          child: Text(selectItemsTooltip),
        ),
        const PopupMenuItem<Object>(
          key: libraryFindDetailsEntryKey,
          value: _findDetailsChoice,
          height: _target,
          child: Text(DetailsSearchText.action),
        ),
      ],
    );
  }
}
