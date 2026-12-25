import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/queue_sheet.dart';

import '../support/queue_harness.dart';

/// Usage: the queue is empty
Future<void> theQueueIsEmpty(WidgetTester tester) async {
  expect(queuedIds(tester), isEmpty);
  expect(find.byKey(queueEmptyKey), findsOneWidget);
  expect(find.byKey(queueClearKey), findsNothing);
}
