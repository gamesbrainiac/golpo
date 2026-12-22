import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/reader_harness.dart';

/// Usage: a Back control returns to the previous place
Future<void> aBackControlReturnsToThePreviousPlace(WidgetTester tester) async {
  await tester.tap(find.byKey(readerBackKey));
  await readerScenario.open.settle(tester);
  final here = readerScenario.open.controller.location!;
  expect(here.chapterIndex, 0);
  expect(here.blockIndex, 0);
  expect(find.byKey(readerBackKey), findsNothing);
}
