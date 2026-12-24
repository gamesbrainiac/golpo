import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';

/// Usage: the user starts the first download
Future<void> theUserStartsTheFirstDownload(WidgetTester tester) async {
  await startDownload(tester);
}
