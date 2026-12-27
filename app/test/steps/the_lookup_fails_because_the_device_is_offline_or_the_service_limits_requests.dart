import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/releases_transport.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/update_check_harness.dart';
import '../support/update_ui_harness.dart';

/// Usage: the lookup fails because the device is offline or the service limits requests
///
/// The start-up check finds the device offline; a later manual check meets
/// the service's rate limit; a third lookup would succeed.
Future<void> theLookupFailsBecauseTheDeviceIsOfflineOrTheServiceLimitsRequests(
  WidgetTester tester,
) async {
  await startUpdateApp(
    tester,
    script: [
      ReleasesTransportFailure.offline,
      status(429),
      okJson(updateRelease('v1.5.0')),
    ],
    location: AppRoutes.settings,
  );
}
