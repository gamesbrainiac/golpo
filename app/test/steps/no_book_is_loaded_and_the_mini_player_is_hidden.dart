import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/playback_restore.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';
import '../support/restore_harness.dart';

/// Usage: no book is loaded and the mini player is hidden
Future<void> noBookIsLoadedAndTheMiniPlayerIsHidden(WidgetTester tester) async {
  expect(
    appContainer(tester).read(playbackRestoreProvider).value,
    RestoreOutcome.noLastBook,
  );
  final engine = appEngine(tester);
  expect(engine.loadRequested, isFalse);
  expect(engine.state.bookId, isNull);
  expect(testPlayer.backend.calls, isEmpty);
  expect(find.byKey(miniPlayerKey), findsNothing);
}
