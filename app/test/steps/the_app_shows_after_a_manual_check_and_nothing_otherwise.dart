import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_banner.dart';

import '../support/update_ui_harness.dart';

/// Usage: the app shows {'You have the latest version'} after a manual check and nothing otherwise
Future<void> theAppShowsAfterAManualCheckAndNothingOtherwise(
  WidgetTester tester,
  String param1,
) async {
  // Before the manual check: no banner, no message.
  expect(find.byKey(updateBannerKey), findsNothing);
  expect(find.text(param1), findsNothing);
  expect(await checkNowAndReadStatus(tester), param1);
  expect(find.byKey(updateBannerKey), findsNothing);
  expect(updateUiRig.transport.requests, hasLength(2));
}
