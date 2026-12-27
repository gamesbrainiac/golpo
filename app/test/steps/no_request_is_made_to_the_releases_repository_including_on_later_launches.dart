import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_banner.dart';
import 'package:golpo/features/updates/update_rows.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../support/outbound_requests.dart';
import '../support/update_check_harness.dart';
import '../support/update_ui_harness.dart';

/// Usage: no request is made to the releases repository, including on later launches
Future<void> noRequestIsMadeToTheReleasesRepositoryIncludingOnLaterLaunches(
  WidgetTester tester,
) async {
  final rig = updateUiRig;
  expect(
    tester.widget<TextButton>(find.byKey(updateCheckNowKey)).onPressed,
    isNull,
    reason: 'Check now does nothing while the switch is off',
  );
  // Days later, the app is started twice more.
  rig.clock.advance(const Duration(days: 3));
  await rig.restart(tester);
  await rig.restart(tester, location: AppRoutes.library);
  expect(find.byKey(updateBannerKey), findsNothing);

  expect(rig.transport.requests.length, updateRequestsBefore);
  expect(updateOutbound!.requests, isEmpty);
  expect(updateOutbound!.toChannel(ReleasesChannel(testReleasesRepo)), isEmpty);
}
