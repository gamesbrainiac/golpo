import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_restore.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'library_harness.dart';
import 'shell_harness.dart';

/// What the killed process left in the library: the last played book, its
/// position and speed, durable (task 2.8 scenarios).
class RestoreScenario {
  /// The last played book's id, once seeded.
  String? bookId;

  /// Its saved position.
  Duration position = const Duration(minutes: 10);

  /// Its saved speed.
  double speed = 1.5;
}

RestoreScenario? _scenario;

/// The scenario state of the running test, created on first use.
RestoreScenario get restoreScenario {
  if (_scenario == null) {
    _scenario = RestoreScenario();
    addTearDown(() => _scenario = null);
  }
  return _scenario!;
}

/// Seeds [title] as the book a killed process was listening to: played,
/// paused at [RestoreScenario.position] with [RestoreScenario.speed], all
/// flushed (a kill keeps only what is durable). The app is not running.
Future<LibraryBook> seedLastPlayedBook({String title = 'Dune'}) async {
  final scenario = restoreScenario;
  final book = await testLibrary.addBook(title, author: 'Frank Herbert');
  final progress = testLibrary.progress;
  await progress.recordPlayed(book.id);
  await progress.setPosition(book.id, scenario.position.inMilliseconds);
  await progress.setSpeed(book.id, scenario.speed);
  await progress.recordPause(book.id);
  await progress.flush();
  scenario.bookId = book.id;
  return book;
}

/// The app's provider container.
ProviderContainer appContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

/// Starts the app (a new process) and waits until the restore that runs
/// after the first frame has finished; returns its outcome. Only fake time
/// passes.
Future<RestoreOutcome> openAppAndAwaitRestore(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  final container = appContainer(tester);
  for (var i = 0; i < 50; i++) {
    final outcome = container.read(playbackRestoreProvider).value;
    if (outcome != null) {
      await tester.pump(const Duration(milliseconds: 10));
      return outcome;
    }
    await tester.pump(const Duration(milliseconds: 10));
  }
  fail('the restore did not finish');
}

/// The engine of the running app.
PlaybackEngine appEngine(WidgetTester tester) =>
    appContainer(tester).read(playbackEngineProvider).requireValue;
