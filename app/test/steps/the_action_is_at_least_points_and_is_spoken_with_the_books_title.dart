import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';

import '../support/downloads_harness.dart';

/// Usage: the action is at least 48 points and is spoken with the book's title
Future<void> theActionIsAtLeastPointsAndIsSpokenWithTheBooksTitle(
  WidgetTester tester,
  num points,
) async {
  final id = downloadsScenario.controller.current.single.id;
  final size = tester.getSize(find.byKey(downloadControlKey(id, 'try-again')));
  expect(size.width, greaterThanOrEqualTo(points));
  expect(size.height, greaterThanOrEqualTo(points));
  expect(find.bySemanticsLabel('Try again for Dracula'), findsOneWidget);
}
