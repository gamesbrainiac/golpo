import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_banner.dart';

import '../support/update_ui_harness.dart';

/// Usage: the app shows no banner and a manual check says {'You have the latest version'}
Future<void> theAppShowsNoBannerAndAManualCheckSays(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(updateBannerKey), findsNothing);
  expect(find.text(param1), findsNothing);
  expect(await checkNowAndReadStatus(tester), param1);
  expect(find.byKey(updateBannerKey), findsNothing);
  expect(updateUiRig.transport.requests, hasLength(2));
}
