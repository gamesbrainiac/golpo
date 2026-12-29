import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the reset confirmation dialog.
const resetConfirmationKey = ValueKey('reset-confirmation');

/// Key of the reset confirmation's Cancel action (focused when it opens).
const resetCancelKey = ValueKey('reset-cancel');

/// Key of the reset confirmation's destructive Reset action.
const resetConfirmKey = ValueKey('reset-confirm');

/// Key of the snack bar that reports a failed progress change.
const progressFailureKey = ValueKey('progress-failure');

/// The change a row action makes to a book's progress.
enum ProgressChange { markFinished, markUnfinished, reset }

/// Applies [change] to the book [bookId].
///
/// A book that is loaded in the player is unloaded first
/// (`BookLauncher.unload`: playback stops and its position is saved), so the
/// position saver cannot write the old position over the change afterwards.
/// The change itself is one transaction in the progress store. The list, the
/// highlighted book and the row read the store live, so they follow by
/// themselves; opening the book again starts from the new position.
final changeProgressProvider =
    Provider<Future<void> Function(String bookId, ProgressChange change)>((
      ref,
    ) {
      return (bookId, change) async {
        await ref.read(bookLauncherProvider).unload(bookId);
        final store = await ref.read(progressStoreProvider.future);
        switch (change) {
          case ProgressChange.markFinished:
            await store.markFinished(bookId);
          case ProgressChange.markUnfinished:
            await store.markUnfinished(bookId);
          case ProgressChange.reset:
            await store.resetProgress(bookId);
        }
      };
    });

/// Applies a change that needs no confirmation and reports a failure.
Future<void> changeProgress(
  BuildContext context,
  WidgetRef ref,
  LibraryBook book,
  ProgressChange change,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await ref.read(changeProgressProvider)(book.id, change);
  } on Object {
    messenger?.showSnackBar(
      SnackBar(
        key: progressFailureKey,
        content: Text('Could not change the progress of "${book.title}".'),
      ),
    );
  }
}

/// Asks to confirm resetting [book] to the start, and when confirmed resets
/// it. Cancel (or dismissing the dialog) changes nothing.
Future<void> confirmAndResetProgress(
  BuildContext context,
  WidgetRef ref,
  LibraryBook book,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => _ResetDialog(title: book.title),
  );
  if (confirmed != true || !context.mounted) return;
  await changeProgress(context, ref, book, ProgressChange.reset);
}

class _ResetDialog extends StatelessWidget {
  const _ResetDialog({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    const minimum = Size(44, 44);
    return AlertDialog(
      key: resetConfirmationKey,
      scrollable: true,
      title: Semantics(
        header: true,
        child: Text('Reset progress of "$title"?'),
      ),
      content: const Text(
        'This sets the book back to the start and marks it as not started. '
        'Your bookmarks are kept.',
      ),
      actions: [
        TextButton(
          key: resetCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: minimum),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: resetConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: minimum,
            backgroundColor: palette.danger,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            'Reset',
            semanticsLabel: 'Reset progress of "$title" to the start',
          ),
        ),
      ],
    );
  }
}
