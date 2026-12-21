import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the delete confirmation dialog.
const deleteConfirmationKey = ValueKey('delete-confirmation');

/// Key of the confirmation's Cancel action (focused when it opens).
const deleteCancelKey = ValueKey('delete-cancel');

/// Key of the confirmation's destructive Delete action.
const deleteConfirmKey = ValueKey('delete-confirm');

/// Key of the "Also delete its text" option, shown only when a book that goes
/// has a linked companion text.
const deleteTextOptionKey = ValueKey('delete-text-option');

/// Label of the option (add-companion-texts spec, "Deleting an audiobook").
const deleteTextOptionLabel = 'Also delete its text';

/// Key of the snack bar that reports a failed or incomplete delete.
const deleteFailureKey = ValueKey('delete-failure');

/// Plural helper: "1 book", "3 books".
String _count(int n, String noun) => n == 1 ? '1 $noun' : '$n ${noun}s';

/// The text of the confirmation for [item] and what deleting it removes.
///
/// It always says that the audio files are removed from the device (there is
/// no keep-files option). A folder states how many books and folders go with
/// it, so the user sees the reach before anything is removed.
String deleteConfirmationMessage(LibraryItem item, DeletionImpact impact) {
  const tail =
      'Your place in the book and its bookmarks go too. This cannot be '
      'undone.';
  if (item is LibraryBook && item.isLinked) {
    return 'This removes "${item.title}" from Golpo. The audio file stays on '
        'your device. $tail';
  }
  if (item is LibraryFolder && impact.linkedBookCount > 0) {
    final linked = _count(impact.linkedBookCount, 'linked book');
    final stays = impact.linkedBookCount == 1 ? 'stays' : 'stay';
    final what = impact.copiedBookCount == 0
        ? 'The audio files stay on your device.'
        : 'It deletes the audio files Golpo stored for '
              '${_count(impact.copiedBookCount, 'book')}; $linked $stays on '
              'your device.';
    final contents = <String>[
      if (impact.bookCount > 0) _count(impact.bookCount, 'book'),
      if (impact.folderCount > 0) _count(impact.folderCount, 'folder'),
    ];
    return 'This removes the folder "${item.title}" and ${contents.join(' and ')} '
        'inside it from Golpo. $what Your place in the books and their '
        'bookmarks go too. This cannot be undone.';
  }
  if (item is LibraryBook) {
    return 'This removes "${item.title}" and deletes its audio files from '
        'this device. $tail';
  }
  final contents = <String>[
    if (impact.bookCount > 0) _count(impact.bookCount, 'book'),
    if (impact.folderCount > 0) _count(impact.folderCount, 'folder'),
  ];
  if (contents.isEmpty) {
    return 'This removes the empty folder "${item.title}".';
  }
  return 'This removes the folder "${item.title}" and ${contents.join(' and ')} '
      'inside it, and deletes their audio files from this device. '
      '${impact.bookCount == 1 ? 'Your place in the book and its bookmarks go too' : 'Your place in the books and their bookmarks go too'}. '
      'This cannot be undone.';
}

/// The message shown when a delete did not (fully) work, or null when it did.
String? deleteResultMessage(DeleteResult result, String itemTitle) {
  switch (result) {
    case DeleteCompleted():
      return null;
    case DeleteCompletedWithLeftovers():
      return 'Deleted "$itemTitle", but some files could not be removed from '
          'this device. They will be removed later.';
    case DeleteFailed(:final bookTitle):
      return 'Could not delete "$bookTitle": a file could not be removed. '
          'It is still in your library.';
  }
}

/// Asks to confirm deleting [item], and when confirmed deletes it through
/// `deleteBookProvider` and reports a failure. Cancel (or dismissing the
/// dialog) changes nothing.
Future<void> confirmAndDelete(
  BuildContext context,
  WidgetRef ref,
  LibraryItem item,
) async {
  DeletionImpact impact;
  try {
    final deleter = await ref.read(libraryDeleterProvider.future);
    impact = await deleter.impact(item.id);
  } on Object {
    impact = const DeletionImpact(exists: true);
  }
  if (!context.mounted) return;
  // Read before the delete: the row (and its context) is gone afterwards.
  final messenger = ScaffoldMessenger.maybeOf(context);
  final closeColor = Theme.of(context).colorScheme.onInverseSurface;
  final alsoDeleteText = ValueNotifier<bool>(false);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _DeleteDialog(
      item: item,
      impact: impact,
      alsoDeleteText: alsoDeleteText,
    ),
  );
  if (confirmed != true) return;
  String? message;
  try {
    final result = await ref.read(deleteBookProvider)(
      item.id,
      alsoDeleteText: alsoDeleteText.value,
    );
    message = deleteResultMessage(result, item.title);
  } on Object {
    message = 'Could not delete "${item.title}". It is still in your library.';
  }
  if (message == null || messenger == null) return;
  messenger.showSnackBar(
    SnackBar(
      key: deleteFailureKey,
      content: Text(message),
      duration: const Duration(seconds: 10),
      showCloseIcon: true,
      closeIconColor: closeColor,
    ),
  );
}

class _DeleteDialog extends StatelessWidget {
  const _DeleteDialog({
    required this.item,
    required this.impact,
    required this.alsoDeleteText,
  });

  final LibraryItem item;
  final DeletionImpact impact;

  /// Holds the option's value for the caller; off when the dialog opens.
  final ValueNotifier<bool> alsoDeleteText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final isFolder = item is LibraryFolder;
    final kind = isFolder ? 'folder' : 'book';
    final keepsFiles = switch (item) {
      LibraryBook(:final isLinked) => isLinked,
      _ => impact.linkedBookCount > 0 && impact.copiedBookCount == 0,
    };
    const minimum = Size(44, 44);
    return AlertDialog(
      key: deleteConfirmationKey,
      scrollable: true,
      title: Semantics(
        header: true,
        child: Text(
          keepsFiles
              ? 'Remove $kind "${item.title}"?'
              : 'Delete $kind "${item.title}"?',
        ),
      ),
      content: impact.textIds.isEmpty
          ? Text(deleteConfirmationMessage(item, impact))
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(deleteConfirmationMessage(item, impact)),
                ValueListenableBuilder<bool>(
                  valueListenable: alsoDeleteText,
                  builder: (context, value, _) => ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: CheckboxListTile(
                      key: deleteTextOptionKey,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: value,
                      onChanged: (v) => alsoDeleteText.value = v ?? false,
                      title: const Text(deleteTextOptionLabel),
                    ),
                  ),
                ),
              ],
            ),
      actions: [
        TextButton(
          key: deleteCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: minimum),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: deleteConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: minimum,
            backgroundColor: palette.danger,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: keepsFiles
              ? Text(
                  'Remove',
                  semanticsLabel: 'Remove "${item.title}" from Golpo',
                )
              : Text(
                  'Delete',
                  semanticsLabel: 'Delete $kind "${item.title}" and its files',
                ),
        ),
      ],
    );
  }
}
