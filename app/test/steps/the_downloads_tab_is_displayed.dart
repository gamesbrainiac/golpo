import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab is displayed
Future<void> theDownloadsTabIsDisplayed(WidgetTester tester) =>
    openDownloadsTab(tester);
