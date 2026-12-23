import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: it reads the whole sentence including the number to check
///
/// One node holds the title, the source, the size and the summary with its
/// count in words. It is the last step of its scenario, so the screen reader
/// is released.
Future<void> itReadsTheWholeSentenceIncludingTheNumberToCheck(
  WidgetTester tester,
) async {
  final node = playerScenario.focusedNode!;
  expect(
    node.label,
    'Test Book, Project Gutenberg, 1.1 MB, '
    '20 of 24 audio chapters matched, 3 to check',
  );
  releaseScreenReader();
}
