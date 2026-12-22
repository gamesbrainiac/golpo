import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: a playing book whose linked text file was removed from storage
Future<void> aPlayingBookWhoseLinkedTextFileWasRemovedFromStorage(
  WidgetTester tester,
) async {
  playerTextScenario
    ..linked = true
    ..fileMissing = true
    ..openWith = ((_) async => const ReaderFileMissing());
  await openPlayerWithText(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
