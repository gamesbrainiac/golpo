import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';
import '../support/notifications_off_world.dart';

/// Usage: downloads continue
///
/// The refusal changed nothing for the download: the request reached the
/// manager, and the app asked the platform once and did not ask again.
Future<void> downloadsContinue(WidgetTester tester) async {
  final reached = startedDownload;
  expect(reached, isNotNull, reason: 'a download ran');
  expect(reached!.requests, hasLength(1));
  expect(testNotifier.requests, 1, reason: 'one prompt, answered with no');
}
