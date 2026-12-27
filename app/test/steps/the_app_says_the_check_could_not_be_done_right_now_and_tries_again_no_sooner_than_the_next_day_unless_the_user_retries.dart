import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_banner.dart';

import '../support/update_ui_harness.dart';

/// Usage: the app says the check could not be done right now and tries again no sooner than the next day unless the user retries
Future<void>
theAppSaysTheCheckCouldNotBeDoneRightNowAndTriesAgainNoSoonerThanTheNextDayUnlessTheUserRetries(
  WidgetTester tester,
) async {
  final rig = updateUiRig;
  const said = 'Could not check right now';
  await showUpdateRows(tester);
  expect(updateStatusText(tester), said);
  expect(find.byKey(updateBannerKey), findsNothing);
  expect(rig.transport.requests, hasLength(1));

  // Automatic checks: none within a day of the failed one.
  rig.clock.advance(const Duration(hours: 23, minutes: 59));
  await rig.restart(tester);
  expect(rig.transport.requests, hasLength(1), reason: 'before the next day');

  // The user retries at once: a request is made (the service limits it).
  expect(await checkNowAndReadStatus(tester), said);
  expect(rig.transport.requests, hasLength(2));

  // The attempt of the retry starts a new day of silence.
  rig.clock.advance(const Duration(hours: 23, minutes: 59));
  await rig.restart(tester);
  expect(rig.transport.requests, hasLength(2), reason: 'before the next day');

  // A day after the last attempt the start-up check asks again.
  rig.clock.advance(const Duration(minutes: 1));
  await rig.restart(tester);
  expect(rig.transport.requests, hasLength(3));
  expect(find.byKey(updateBannerKey), findsOneWidget);
}
