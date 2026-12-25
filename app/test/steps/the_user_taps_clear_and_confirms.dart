import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/queue_sheet.dart';

import '../support/queue_harness.dart';

/// Usage: the user taps clear and confirms
///
/// With two books queued: the confirmation says how many it removes.
Future<void> theUserTapsClearAndConfirms(WidgetTester tester) async {
  await queueBooks(tester, ['Emma', 'Persuasion']);
  await openQueueSheet(tester);
  await tester.tap(find.byKey(queueClearKey));
  await tester.pumpAndSettle();
  expect(find.text(queueClearText(2)), findsOneWidget);
  await tester.tap(find.byKey(queueClearConfirmKey));
  await tester.pumpAndSettle();
}
