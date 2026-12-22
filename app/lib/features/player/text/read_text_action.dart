/// What the Companion text card's Read action does (add-companion-texts task
/// 2.15): remember the Text tab for the book, make the book the player's book
/// without starting playback, and open the full-screen player.
///
/// If another book is loaded the user is asked first; cancelling changes
/// nothing (the remembered tab included). A book that is the loaded one is
/// left as it is (playing or paused): only the tab and the player change.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_navigation.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the switch-book confirmation.
const readSwitchDialogKey = ValueKey('read-switch-dialog');
const readSwitchConfirmKey = ValueKey('read-switch-confirm');
const readSwitchCancelKey = ValueKey('read-switch-cancel');

/// The question of the confirmation.
String readSwitchQuestion(String title) => 'Switch the player to "$title"?';

/// Runs Read for [bookId] from the card in [context].
Future<void> readCompanionText(
  BuildContext context,
  Ref ref,
  String bookId,
) async {
  final engine = await ref.read(playbackEngineProvider.future);
  final loaded = engine.state.bookId;
  if (loaded != null && loaded != bookId) {
    final repository = await ref.read(libraryRepositoryProvider.future);
    final title = (await repository.getBook(bookId))?.book.title ?? 'this book';
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: readSwitchDialogKey,
        title: Text(readSwitchQuestion(title)),
        content: const Text(
          'The book now in the player is paused and kept at its place.',
        ),
        actions: [
          TextButton(
            key: readSwitchCancelKey,
            autofocus: true,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: readSwitchConfirmKey,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Switch'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  await ref.read(playerTabControllerProvider).select(bookId, PlayerTab.text);
  // `load` prepares the book paused; a playing book is not touched.
  if (loaded != bookId) await engine.load(bookId);
  if (!context.mounted) return;
  final router = GoRouter.maybeOf(context);
  if (router != null) showPlayerRoute(router);
}
