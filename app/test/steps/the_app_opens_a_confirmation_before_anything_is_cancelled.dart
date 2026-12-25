import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the app opens a confirmation before anything is cancelled
///
/// The Downloads tab's own dialog, "Cancel Dracula?", is open and nothing
/// was cancelled; keeping the download leaves the queue as it was.
Future<void> theAppOpensAConfirmationBeforeAnythingIsCancelled(
  WidgetTester tester,
) async {
  final world = progressNotificationWorld;
  expect(world.confirmations, ['Dracula']);
  expect(find.text('Cancel Dracula?'), findsOneWidget);
  expect(world.controller.calls.where((c) => c.startsWith('cancel:')), isEmpty);
  await tester.tap(find.text('Keep downloading'));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(world.controller.calls.where((c) => c.startsWith('cancel:')), isEmpty);
  expect(world.platform.shown.title, 'Dracula');
}
