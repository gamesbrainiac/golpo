import 'package:flutter_test/flutter_test.dart';

import '../support/unsaved_input_harness.dart';

/// Usage: the listener has typed a token on the AI summaries page and a notification opens the Downloads tab
Future<void>
theListenerHasTypedATokenOnTheAiSummariesPageAndANotificationOpensTheDownloadsTab(
  WidgetTester tester,
) async {
  await openTypedAiPage(tester, token: typedToken);
  leaveForDownloads = goToDownloads;
  await leaveForDownloads(tester);
}
