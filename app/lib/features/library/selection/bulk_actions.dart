import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/organize/new_folder_dialog.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/progress_actions.dart';
import 'package:golpo/features/library/selection/selection_state.dart';
import 'package:golpo/features/library/widgets/scrolling_dialog.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Bulk actions of the selection. Each one applies the single-item operation to
// every selected item (`changeProgressProvider`, `repo.move`,
// `deleteBookProvider`, `LibraryBinder`), so the rules of the single flows
// hold: the player unloads a book before it changes, a delete removes what
// the single delete removes and keeps what it keeps. A failure never stops
// the rest and never hides: the items that failed are named in a dialog and
// stay selected, the others are done.

const bulkResultKey = ValueKey('bulk-result');
const bulkResultOkKey = ValueKey('bulk-result-ok');
const bulkDoneKey = ValueKey('bulk-done');
const bulkDeleteConfirmationKey = ValueKey('bulk-delete-confirmation');
const bulkDeleteCancelKey = ValueKey('bulk-delete-cancel');
const bulkDeleteConfirmKey = ValueKey('bulk-delete-confirm');
const bindDialogKey = ValueKey('bind-dialog');
const bindTitleFieldKey = ValueKey('bind-title');
const bindCancelKey = ValueKey('bind-cancel');
const bindConfirmKey = ValueKey('bind-confirm');

const _target = Size(48, 48);

String _count(int n, String noun) => n == 1 ? '1 $noun' : '$n ${noun}s';

/// One item an action could not apply to, and why.
class BulkFailure {
  const BulkFailure(this.item, this.reason);
  final LibraryItem item;
  final String reason;
}

/// The books (in selection order) among [items].
List<LibraryBook> _books(List<LibraryItem> items) => [
  for (final i in items)
    if (i is LibraryBook) i,
];

/// Ends an action: success leaves selection mode; a partial or full failure
/// names the items that failed (they stay selected, the rest are done).
Future<void> _finish(
  BuildContext context,
  LibrarySelectionNotifier selection, {
  required String doneText,
  required List<LibraryItem> attempted,
  required List<BulkFailure> failures,
  String? note,
}) async {
  final okCount = attempted.length - failures.length;
  final failedIds = {for (final f in failures) f.item.id};
  if (failures.isEmpty) {
    selection.exit();
  } else {
    selection.retain(failedIds);
  }
  if (!context.mounted) return;
  if (failures.isEmpty) {
    final text = note == null ? doneText : '$doneText $note';
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
    announceSelection(context, '$text. $selectionModeOffText');
    return;
  }
  final summary = okCount == 0
      ? 'Nothing was changed.'
      : '$okCount of ${attempted.length} done: $doneText';
  announceSelection(context, '${failures.length} failed. $summary');
  await showDialog<void>(
    context: context,
    builder: (_) => _ResultDialog(summary: summary, failures: failures),
  );
}

class _ResultDialog extends StatelessWidget {
  const _ResultDialog({required this.summary, required this.failures});

  final String summary;
  final List<BulkFailure> failures;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: bulkResultKey,
      scrollable: true,
      title: Semantics(
        header: true,
        child: Text(
          failures.isEmpty
              ? 'Could not do that'
              : '${_count(failures.length, 'item')} failed',
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(summary),
          const SizedBox(height: 8),
          for (final f in failures)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('"${f.item.title}": ${f.reason}'),
            ),
          const SizedBox(height: 8),
          Text(
            failures.isEmpty
                ? 'Your selection is kept.'
                : 'The items that failed stay selected.',
          ),
        ],
      ),
      actions: [
        TextButton(
          key: bulkResultOkKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: _target),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    );
  }
}

/// Marks the selected books finished (folders have no progress and are left
/// out).
Future<void> bulkMarkFinished(
  BuildContext context,
  WidgetRef ref,
  LibrarySelectionNotifier selection,
  List<LibraryItem> items,
) async {
  final books = _books(items);
  if (books.isEmpty) return;
  final failures = <BulkFailure>[];
  for (final book in books) {
    try {
      await ref.read(changeProgressProvider)(
        book.id,
        ProgressChange.markFinished,
      );
    } on Object {
      failures.add(BulkFailure(book, 'The progress could not be changed.'));
    }
  }
  if (!context.mounted) return;
  await _finish(
    context,
    selection,
    doneText: 'Marked ${_count(books.length, 'book')} finished',
    attempted: books,
    failures: failures,
  );
}

/// Asks for a folder and moves every selected item into it, one `repo.move`
/// each (the single move: cycle and name-conflict rules included), or all of
/// them at once into a new folder.
Future<void> bulkMove(
  BuildContext context,
  WidgetRef ref,
  LibrarySelectionNotifier selection,
  List<LibraryItem> items,
) async {
  if (items.isEmpty) return;
  final picked = await pickBulkMoveTarget(context, ref, items);
  if (picked == null || !context.mounted) return;
  if (picked.isNewFolder) {
    // One transaction: all of them go, or the selection stays as it is.
    final moved = await moveIntoNamedFolder(
      context,
      ref,
      items,
      parentId: selection.parentId,
    );
    if (moved) selection.exit();
    return;
  }
  final repo = await ref.read(libraryRepositoryProvider.future);
  final failures = <BulkFailure>[];
  for (final item in items) {
    try {
      await repo.move(item.id, newParentId: picked.folder?.id);
    } on Object catch (error) {
      failures.add(BulkFailure(item, organizeFailureMessage(error, item)));
    }
  }
  if (!context.mounted) return;
  final target = picked.folder == null
      ? 'Library'
      : '"${picked.folder!.title}"';
  await _finish(
    context,
    selection,
    doneText:
        'Moved ${_count(items.length - failures.length, 'item')} to $target',
    attempted: items,
    failures: failures,
  );
}

/// Why a bind was refused, in words.
String bindRefusalText(BindRefusal refusal) => switch (refusal) {
  BindRefusal.tooFewBooks => 'Select at least two books to bind.',
  BindRefusal.notFound => 'A selected book is no longer in your library.',
  BindRefusal.multiPart => 'A selected book already has several parts.',
  BindRefusal.noFiles => 'A selected book has no audio file.',
  BindRefusal.copiedPart =>
    'Only books linked from your device can be bound; a selected book was '
        'copied into Golpo.',
  BindRefusal.fileMissing => 'A selected book\'s file is missing.',
  BindRefusal.bookPlaying => 'A selected book is playing.',
  BindRefusal.invalidTitle => 'The title is empty or too long.',
};

/// The binder over the open library (add-library 3.6).
final libraryBinderProvider = FutureProvider<LibraryBinder>((ref) async {
  final availability = await ref.watch(libraryAvailabilityProvider.future);
  return LibraryBinder(
    await ref.watch(libraryDatabaseProvider.future),
    features: ref.watch(libraryFeatureRegistryProvider),
    checkAvailability: availability.checkBook,
  );
});

/// Asks for a title (default: the first selected book's) and binds the
/// selected books, in the order they were selected, into one. All or nothing:
/// the core refuses a whole bind (copied, multi-part or missing books, folders
/// in the selection) and the reason is shown with the books left selected.
Future<void> bulkBind(
  BuildContext context,
  WidgetRef ref,
  LibrarySelectionNotifier selection,
  List<LibraryItem> items,
) async {
  final books = _books(items);
  if (books.length < 2 || books.length != items.length) {
    await showDialog<void>(
      context: context,
      builder: (_) => _ResultDialog(
        summary: books.length != items.length
            ? 'Only books can be bound. Deselect the folders.'
            : bindRefusalText(BindRefusal.tooFewBooks),
        failures: const [],
      ),
    );
    return;
  }
  final title = await showDialog<String>(
    context: context,
    builder: (_) =>
        _BindDialog(initial: books.first.title, count: books.length),
  );
  if (title == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final BindOutcome outcome;
  try {
    // As every other change to a book, a loaded book is unloaded first (it
    // stops and its position is saved before the books are joined).
    final launcher = ref.read(bookLauncherProvider);
    for (final book in books) {
      await launcher.unload(book.id);
    }
    final binder = await ref.read(libraryBinderProvider.future);
    outcome = await binder.bind([for (final b in books) b.id], title: title);
  } on Object {
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('Could not bind the books. Nothing was changed.'),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  final bound = outcome.book;
  if (bound != null) {
    selection.exit();
    final text = 'Bound ${_count(books.length, 'book')} into "${bound.title}"';
    messenger?.showSnackBar(SnackBar(content: Text(text)));
    announceSelection(context, '$text. $selectionModeOffText');
    return;
  }
  final reason = bindRefusalText(outcome.refusal!);
  announceSelection(context, 'Could not bind. $reason');
  await showDialog<void>(
    context: context,
    builder: (_) => _ResultDialog(
      summary: 'Nothing was changed. $reason',
      failures: const [],
    ),
  );
}

class _BindDialog extends StatefulWidget {
  const _BindDialog({required this.initial, required this.count});

  final String initial;
  final int count;

  @override
  State<_BindDialog> createState() => _BindDialogState();
}

class _BindDialogState extends State<_BindDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScrollingDialog(
      key: bindDialogKey,
      title: Semantics(header: true, child: Text('Bind ${widget.count} books')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'The books become the parts of one book, in the order you '
            'selected them. Unbind it later to get them back.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: bindTitleFieldKey,
            controller: _controller,
            maxLength: maxBookTitleLength,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: bindCancelKey,
          style: TextButton.styleFrom(minimumSize: _target),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: bindConfirmKey,
          style: FilledButton.styleFrom(minimumSize: _target),
          onPressed: () {
            final t = _controller.text.trim();
            if (t.isNotEmpty) Navigator.of(context).pop(t);
          },
          child: const Text('Bind'),
        ),
      ],
    );
  }
}

/// The confirmation text for deleting the selection: how many items, and
/// what happens to their files.
String bulkDeleteMessage(List<LibraryItem> items, DeletionImpact total) {
  final folders = items.whereType<LibraryFolder>().length;
  final books = items.length - folders;
  final what = [
    if (books > 0) _count(books, 'book'),
    if (folders > 0) _count(folders, 'folder'),
  ].join(' and ');
  final inside = total.bookCount - books;
  final reach = folders == 0 || inside <= 0
      ? ''
      : ' Folders take ${_count(inside, 'book')} inside them with them.';
  final String files;
  if (total.bookCount == 0) {
    files = 'No audio files are deleted.';
  } else if (total.linkedBookCount == 0) {
    files =
        'This deletes the audio files of '
        '${total.bookCount == 1 ? 'the book' : 'all ${total.bookCount} books'} '
        'from this device.';
  } else if (total.copiedBookCount == 0) {
    files =
        'The audio files stay on your device: they are linked, not '
        'copied.';
  } else {
    files =
        'This deletes the audio files Golpo stored for '
        '${_count(total.copiedBookCount, 'book')}; '
        '${_count(total.linkedBookCount, 'linked book')} '
        '${total.linkedBookCount == 1 ? 'stays' : 'stay'} on your device.';
  }
  return 'This removes $what from Golpo.$reach $files Your place in the '
      'books and their bookmarks go too. This cannot be undone.';
}

/// Confirms, then deletes every selected item through `deleteBookProvider`
/// (the one delete path: playing books unload first, linked files stay).
Future<void> bulkDelete(
  BuildContext context,
  WidgetRef ref,
  LibrarySelectionNotifier selection,
  List<LibraryItem> items,
) async {
  if (items.isEmpty) return;
  var total = const DeletionImpact(exists: true);
  try {
    final deleter = await ref.read(libraryDeleterProvider.future);
    final bookIds = <String>{};
    final textIds = <String>{};
    var linked = 0;
    var folders = 0;
    for (final item in items) {
      final impact = await deleter.impact(item.id);
      folders += impact.folderCount;
      linked += impact.linkedBookCount;
      bookIds.addAll(impact.bookIds);
      textIds.addAll(impact.textIds);
    }
    total = DeletionImpact(
      exists: true,
      bookIds: bookIds.toList(),
      folderCount: folders,
      linkedBookCount: linked,
      textIds: textIds.toList(),
    );
  } on Object {
    // Unknown reach: the message then says only what is certain.
    total = DeletionImpact(
      exists: true,
      bookIds: [for (final b in _books(items)) b.id],
      linkedBookCount: _books(items).where((b) => b.isLinked).length,
    );
  }
  if (!context.mounted) return;
  final alsoDeleteText = ValueNotifier<bool>(false);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => _BulkDeleteDialog(
      items: items,
      impact: total,
      alsoDeleteText: alsoDeleteText,
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final failures = <BulkFailure>[];
  var leftovers = false;
  for (final item in items) {
    try {
      final result = await ref.read(deleteBookProvider)(
        item.id,
        alsoDeleteText: alsoDeleteText.value,
      );
      switch (result) {
        case DeleteCompleted():
          break;
        case DeleteCompletedWithLeftovers():
          leftovers = true;
        case DeleteFailed():
          failures.add(
            BulkFailure(item, deleteResultMessage(result, item.title)!),
          );
      }
    } on Object {
      failures.add(
        BulkFailure(
          item,
          'It could not be deleted. It is still in your library.',
        ),
      );
    }
  }
  if (!context.mounted) return;
  await _finish(
    context,
    selection,
    doneText: 'Deleted ${_count(items.length - failures.length, 'item')}',
    note: leftovers
        ? '. Some files could not be removed and will be removed later'
        : null,
    attempted: items,
    failures: failures,
  );
}

class _BulkDeleteDialog extends StatelessWidget {
  const _BulkDeleteDialog({
    required this.items,
    required this.impact,
    required this.alsoDeleteText,
  });

  final List<LibraryItem> items;
  final DeletionImpact impact;
  final ValueNotifier<bool> alsoDeleteText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final keepsFiles = impact.bookCount > 0 && impact.copiedBookCount == 0;
    final message = Text(bulkDeleteMessage(items, impact));
    return AlertDialog(
      key: bulkDeleteConfirmationKey,
      scrollable: true,
      title: Semantics(
        header: true,
        child: Text(
          '${keepsFiles ? 'Remove' : 'Delete'} ${_count(items.length, 'item')}?',
        ),
      ),
      content: impact.textIds.isEmpty
          ? message
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                message,
                ValueListenableBuilder<bool>(
                  valueListenable: alsoDeleteText,
                  builder: (context, value, _) => ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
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
          key: bulkDeleteCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: _target),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: bulkDeleteConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: _target,
            backgroundColor: palette.danger,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            keepsFiles ? 'Remove' : 'Delete',
            semanticsLabel: keepsFiles
                ? 'Remove ${_count(items.length, 'item')} from Golpo'
                : 'Delete ${_count(items.length, 'item')} and their files',
          ),
        ),
      ],
    );
  }
}
