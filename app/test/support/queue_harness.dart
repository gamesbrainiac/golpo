import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/queue_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import 'library_harness.dart';
import 'player_ui_harness.dart';
import 'shell_harness.dart';

/// Creates a one-file book titled [title] in the test library.
Future<LibraryBook> seedQueueBook(String title) {
  return testLibrary.repository.createBook(
    NewBook(
      title: title,
      files: const [NewBookFile(relativePath: 'a.mp3', durationMs: 600000)],
    ),
  );
}

/// The engine of the running app, once it exists.
Future<PlaybackEngine> queueEngine(WidgetTester tester) async {
  final container = appContainer(tester);
  container.listen(playbackEngineProvider, (_, _) {});
  for (var i = 0; i < 100; i++) {
    final engine = container.read(playbackEngineProvider).value;
    if (engine != null) return engine;
    await tester.pump(const Duration(milliseconds: 10));
  }
  throw StateError('the playback engine never started');
}

/// Seeds [titles] as library books (after the scenario's own book), loads the
/// scenario's book in the player and puts the seeded books in the queue.
Future<List<LibraryBook>> queueBooks(
  WidgetTester tester,
  List<String> titles,
) async {
  // The scenario's book is loaded first: seeded after it, the extra rows sit
  // below it, and in a short window at large text the row to tap would be
  // pushed off the screen.
  await ensureBookLoaded(tester);
  final books = [for (final t in titles) await seedQueueBook(t)];
  final engine = await queueEngine(tester);
  for (final b in books) {
    engine.queue.add(b.id);
  }
  await tester.pump(const Duration(milliseconds: 10));
  return books;
}

/// Opens the full-screen player and from it the queue sheet.
Future<void> openQueueSheet(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await tester.tap(find.byKey(playerQueueKey));
  await tester.pumpAndSettle();
}

/// Chooses "Add to queue" in the actions menu of the row titled [title] and
/// lets the snack bar show (without letting it time out).
Future<void> addToQueueFromRow(WidgetTester tester, String title) async {
  await ensureGolpoApp(tester);
  await tester.tap(find.byTooltip('Actions for $title'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(rowAddToQueueKey));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The queued ids of the running app's engine.
List<String> queuedIds(WidgetTester tester) =>
    appContainer(tester).read(playQueueProvider).value ??
    appEngine(tester).queue.ids;
