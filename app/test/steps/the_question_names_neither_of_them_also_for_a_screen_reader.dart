import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: the question names neither of them, also for a screen reader
Future<void> theQuestionNamesNeitherOfThemAlsoForAScreenReader(
  WidgetTester tester,
) async {
  expect(unsavedQuestion, findsOneWidget);
  final words = [
    ...wordsIn(tester, unsavedQuestion),
    for (final node in tester.semantics.simulatedAccessibilityTraversal())
      '${node.label} ${node.value} ${node.hint}',
  ].join('\n');
  expect(words, contains('Keep editing'));
  for (final secret in [typedAddress, 'attic.example', typedToken]) {
    expect(words, isNot(contains(secret)));
  }
  releaseScreenReader();
}
