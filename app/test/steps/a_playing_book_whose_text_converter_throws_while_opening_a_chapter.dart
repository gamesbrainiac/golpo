import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: a playing book whose text converter throws while opening a chapter
Future<void> aPlayingBookWhoseTextConverterThrowsWhileOpeningAChapter(
  WidgetTester tester,
) async {
  playerTextScenario
    ..linked = true
    ..openWith = ((_) async => throw StateError('the converter broke'));
  await openPlayerWithText(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
