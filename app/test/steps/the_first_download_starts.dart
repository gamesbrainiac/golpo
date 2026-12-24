import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';

/// Usage: the first download starts
///
/// An audiobook download goes through the sink the app wires; the notifier
/// creates the channels and may ask for the permission.
Future<void> theFirstDownloadStarts(WidgetTester tester) async {
  await startDownload(tester);
}
