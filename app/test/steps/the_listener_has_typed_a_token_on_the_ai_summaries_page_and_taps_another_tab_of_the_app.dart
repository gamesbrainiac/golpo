import 'package:flutter_test/flutter_test.dart';

import '../support/unsaved_input_harness.dart';

/// Usage: the listener has typed a token on the AI summaries page and taps another tab of the app
Future<void>
theListenerHasTypedATokenOnTheAiSummariesPageAndTapsAnotherTabOfTheApp(
  WidgetTester tester,
) async {
  await openTypedAiPage(tester, token: typedToken);
  await leaveForDownloads(tester);
}
