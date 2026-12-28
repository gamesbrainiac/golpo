import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the audio enters a chapter without a matching text
Future<void> theAudioEntersAChapterWithoutAMatchingText(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  tab.follow
    ..matches([0, 1, null, 3, 4, 5, 6, 7])
    ..audio(2);
  await tab.settle(tester);
}
