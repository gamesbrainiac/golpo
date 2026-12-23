import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab is shown again or the app returns to the foreground
Future<void> theDownloadsTabIsShownAgainOrTheAppReturnsToTheForeground(
  WidgetTester tester,
) async {
  await openDownloadsTab(tester);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
}
