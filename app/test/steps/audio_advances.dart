import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: audio advances
///
/// Three seconds of audio, one second at a time, noting the three times
/// at the start and after each second.
Future<void> audioAdvances(WidgetTester tester) async {
  String text(Key key) => tester.widget<Text>(find.byKey(key)).data!;
  void note() => playerScenario.timesSeen.add((
    text(playerElapsedKey),
    text(playerChapterRemainingKey),
    text(playerBookRemainingKey),
  ));
  note();
  for (var i = 0; i < 3; i++) {
    testPlayer.clock.advance(const Duration(seconds: 1));
    await settlePlayer(tester);
    note();
  }
}
