import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/queue_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the snack bar that confirms "Add to queue".
const queueAddedKey = ValueKey('queue-added');

/// The title shown for a queued book the library no longer has.
const unknownQueuedBookText = 'Unknown book';

/// The queued book ids, head first, live. The queue is the engine's in-memory
/// [PlayQueue] (it is not persisted: see its documentation).
final playQueueProvider = StreamProvider<List<String>>((ref) async* {
  final engine = await ref.watch(playbackEngineProvider.future);
  yield engine.queue.ids;
  yield* engine.queue.changes;
});

/// The title of the library book [bookId], for the queue list.
final queuedBookTitleProvider = FutureProvider.autoDispose
    .family<String, String>((ref, bookId) async {
      final repo = await ref.watch(libraryRepositoryProvider.future);
      return (await repo.getItem(bookId))?.title ?? unknownQueuedBookText;
    });

/// What a screen reader hears after "Add to queue" for [title].
String queueAddedText(String title, int position) =>
    'Added $title to the queue, position $position';

/// What a screen reader hears when [title] is queued already.
String queueAlreadyText(String title, int position) =>
    '$title is already in the queue, position $position';

/// Appends [bookId] to the play queue and says so in a snack bar (a live
/// region, so a screen reader reads it) with a "View queue" action.
Future<void> addToQueue(
  BuildContext context,
  WidgetRef ref, {
  required String bookId,
  required String title,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final engine = await ref.read(playbackEngineProvider.future);
  final already = engine.queue.ids.contains(bookId);
  engine.queue.add(bookId);
  final position = engine.queue.ids.indexOf(bookId) + 1;
  if (messenger == null) return;
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: queueAddedKey,
        content: Text(
          already
              ? queueAlreadyText(title, position)
              : queueAddedText(title, position),
        ),
        action: SnackBarAction(
          label: 'View queue',
          onPressed: () {
            if (context.mounted) unawaited(showQueueSheet(context));
          },
        ),
      ),
    );
}
