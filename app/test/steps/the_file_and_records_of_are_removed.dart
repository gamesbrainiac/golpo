import 'package:flutter_test/flutter_test.dart';

import '../support/unlinked_texts_harness.dart';

/// Usage: the file and records of {'Dracula'} are removed
Future<void> theFileAndRecordsOfAreRemoved(
  WidgetTester tester,
  String param1,
) async {
  final text = unlinkedTextTitled(param1);
  expect(unlinkedScenario.port.calls, contains('delete:${text.id}'));
  expect(
    unlinkedScenario.port.texts.map((t) => t.id),
    isNot(contains(text.id)),
  );
  expect(find.text(param1), findsNothing);
}
