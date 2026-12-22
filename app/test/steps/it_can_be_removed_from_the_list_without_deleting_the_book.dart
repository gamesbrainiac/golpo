import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: it can be removed from the list without deleting the book
Future<void> itCanBeRemovedFromTheListWithoutDeletingTheBook(
  WidgetTester tester,
) async {
  await tester.tap(find.text('Remove from list'));
  await tester.pump();
  final calls = downloadsScenario.controller.calls;
  expect(calls.where((c) => c.startsWith('clear:')), hasLength(1));
  // Cancel is what deletes data; clearing the list entry never calls it.
  expect(calls.where((c) => c.startsWith('cancel:')), isEmpty);
  expect(find.text('Dracula'), findsNothing);
}
