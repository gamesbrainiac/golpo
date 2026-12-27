import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: listening finds the words in text chapter {7}
Future<void> listeningFindsTheWordsInTextChapter(
  WidgetTester tester,
  num param1,
) async {
  final tab = listeningTab;
  tab.narrator = (_, _) => (param1.toInt() - 1, estimatedBlock);
  await tab.pause(tester);
}
