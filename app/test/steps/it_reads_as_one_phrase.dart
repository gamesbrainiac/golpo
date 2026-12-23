import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: it reads {'Dracula, Bram Stoker, English, EPUB 1.1 MB and TXT 800 KB, Free text'} as one phrase
Future<void> itReadsAsOnePhrase(WidgetTester tester, String phrase) async {
  expect(playerScenario.focusedNode!.label, phrase);
  releaseScreenReader();
}
