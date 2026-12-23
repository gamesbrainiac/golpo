import 'package:flutter_test/flutter_test.dart';

import '../support/remove_downloads_harness.dart';

/// Usage: the {2} downloads are cancelled and the result says {'Removed Mock Store. 2 downloads cancelled.'}
Future<void> theDownloadsAreCancelledAndTheResultSays(
  WidgetTester tester,
  num param1,
  String param2,
) async {
  expect(removeScenarioDownloads.calls, ['cancelAll:mock-store']);
  expect(find.text(param2), findsOneWidget);
  expect(param1, 2);
}
