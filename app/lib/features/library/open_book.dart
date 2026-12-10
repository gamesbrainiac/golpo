import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/player/full_screen_player.dart'
    show playerRoutePath;
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

/// Key of the missing-file recovery dialog.
const missingFileDialogKey = ValueKey('missing-file-dialog');

/// Key of the dialog's Cancel action.
const missingFileCancelKey = ValueKey('missing-file-cancel');

/// Key of the dialog's "Find the file" action.
const missingFileLocateKey = ValueKey('missing-file-locate');

/// Key of the dialog's "Remove from library" action.
const missingFileRemoveKey = ValueKey('missing-file-remove');

/// What a tap on the row of [book] does: check its files, then ask the
/// player to open it through `bookLauncherProvider`, and open the
/// full-screen player over the Library once it has the book (player-ui spec,
/// "Tap a book in the library"; the mini player shows underneath). A book
/// whose files are all missing gets the recovery dialog instead, and the
/// player is not asked. A partly missing book opens (the player skips or
/// retries the absent parts).
///
/// With [resume] (the continue-listening card) the launcher is asked to
/// resume instead: a book that is loaded already only starts playing; the
/// rest of the flow is the same, so the card and the row behave alike.
Future<void> openBook(
  BuildContext context,
  WidgetRef ref,
  LibraryBook book, {
  bool resume = false,
}) async {
  final launcher = ref.read(bookLauncherProvider);
  final status = await _checkedStatus(ref, book.id);
  if (!context.mounted) return;
  if (status == AvailabilityStatus.missing) {
    await showMissingFileDialog(context, title: book.title);
    return;
  }
  final result = await (resume
      ? launcher.resume(book.id)
      : launcher.open(book.id));
  if (!context.mounted) return;
  switch (result) {
    case BookLaunchResult.opened:
      _showPlayer(context);
    case BookLaunchResult.missingFiles:
      await showMissingFileDialog(context, title: book.title);
    case BookLaunchResult.notFound:
      // The book was deleted meanwhile; its row is going away.
      break;
  }
}

/// The routers that have a full-screen player pushed by [_showPlayer] still
/// open (the route location changes only after the push is processed).
final _playerPushed = Expando<bool>('player pushed');

/// Opens the full-screen player unless it is open already (a double tap
/// opens it once).
void _showPlayer(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null || _playerPushed[router] == true) return;
  if (router.routerDelegate.currentConfiguration.uri.path == playerRoutePath) {
    return;
  }
  _playerPushed[router] = true;
  unawaited(
    router
        .push<void>(playerRoutePath)
        .whenComplete(() => _playerPushed[router] = null),
  );
}

/// Checks the files of [bookId] now. A check that cannot run (no database
/// yet, a checker error) leaves the book to the player, which reports
/// missing files itself.
Future<AvailabilityStatus> _checkedStatus(WidgetRef ref, String bookId) async {
  try {
    final availability = await ref.read(libraryAvailabilityProvider.future);
    final result = await availability.checkBook(bookId);
    return result?.status ?? AvailabilityStatus.available;
  } on Object {
    return AvailabilityStatus.available;
  }
}

/// Explains that the files of [title] are gone and offers the recovery
/// choices of the spec: find the file again, remove the entry, or cancel.
///
/// Finding the file and removing the entry arrive with the missing-file
/// actions task (add-library 1.10, LIB-110), which enables them here; until
/// then they are shown disabled so the choices are visible and Cancel is the
/// only live action.
Future<void> showMissingFileDialog(
  BuildContext context, {
  required String title,
  VoidCallback? onLocate,
  VoidCallback? onRemove,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: missingFileDialogKey,
      title: const Text('File missing'),
      content: Text(
        'The audio files of "$title" are not on this device any more. '
        'Your place in the book is kept.',
      ),
      actions: [
        TextButton(
          key: missingFileLocateKey,
          onPressed: onLocate,
          child: const Text('Find the file'),
        ),
        TextButton(
          key: missingFileRemoveKey,
          onPressed: onRemove,
          child: const Text('Remove from library'),
        ),
        TextButton(
          key: missingFileCancelKey,
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}
