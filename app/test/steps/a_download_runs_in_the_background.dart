import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';

/// Usage: a download runs in the background
///
/// See [runBackgroundDownload]: the download starts and the three types try
/// to post, the way the engines will.
Future<void> aDownloadRunsInTheBackground(WidgetTester tester) =>
    runBackgroundDownload(tester);
