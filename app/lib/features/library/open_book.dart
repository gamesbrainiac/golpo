import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/player/player_navigation.dart';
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
    await _showRecovery(context, ref, book);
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
      await _showRecovery(context, ref, book);
    case BookLaunchResult.notFound:
      // The book was deleted meanwhile; its row is going away.
      break;
  }
}

/// The recovery dialog of [book] with its actions: find the files again
/// (the picker and copy of `locateMissingFiles`) or remove the book (the
/// delete confirmation of `confirmAndDelete`, so every destructive action
/// asks the same way).
Future<void> _showRecovery(
  BuildContext context,
  WidgetRef ref,
  LibraryBook book,
) {
  return showMissingFileDialog(
    context,
    title: book.title,
    needsDownload:
        ref
            .read(libraryAvailabilityProvider)
            .value
            ?.availabilityOf(book.id)
            ?.needsDownload ??
        false,
    onLocate: () => unawaited(locateMissingFiles(context, ref, book)),
    onRemove: () => unawaited(confirmAndDelete(context, ref, book)),
  );
}

/// Opens the full-screen player unless it is open already (a double tap
/// opens it once).
void _showPlayer(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router != null) showPlayerRoute(router);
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

/// Explains that the files of [title] are gone, or with [needsDownload] that
/// they are only in a cloud service (Golpo never downloads them unasked), and
/// offers the recovery
/// choices of the spec: find the file again, remove the entry, or cancel.
///
/// A choice closes the dialog and then calls [onLocate] or [onRemove]; a
/// choice without a callback is shown disabled. Each action is labelled for
/// a screen reader with the book it acts on.
Future<void> showMissingFileDialog(
  BuildContext context, {
  required String title,
  bool needsDownload = false,
  VoidCallback? onLocate,
  VoidCallback? onRemove,
}) {
  const minimum = Size(48, 48);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      VoidCallback? closeThen(VoidCallback? action) {
        if (action == null) return null;
        return () {
          Navigator.of(dialogContext).pop();
          action();
        };
      }

      return AlertDialog(
        key: missingFileDialogKey,
        scrollable: true,
        title: Semantics(
          header: true,
          child: Text(needsDownload ? 'Not downloaded' : 'File missing'),
        ),
        content: Text(
          needsDownload
              ? 'The audio files of "$title" are in iCloud or another cloud '
                    'service and not on this device. Download them in the '
                    'Files app, then open the book again. Your place in the '
                    'book is kept.'
              : 'The audio files of "$title" are not on this device any more. '
                    'Your place in the book is kept.',
        ),
        actions: [
          TextButton(
            key: missingFileLocateKey,
            style: TextButton.styleFrom(minimumSize: minimum),
            onPressed: closeThen(onLocate),
            child: Text(
              'Find the file',
              semanticsLabel: 'Find the file for $title',
            ),
          ),
          TextButton(
            key: missingFileRemoveKey,
            style: TextButton.styleFrom(minimumSize: minimum),
            onPressed: closeThen(onRemove),
            child: Text(
              'Remove from library',
              semanticsLabel: 'Remove $title from library',
            ),
          ),
          TextButton(
            key: missingFileCancelKey,
            autofocus: true,
            style: TextButton.styleFrom(minimumSize: minimum),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      );
    },
  );
}
