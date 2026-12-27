import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_rows.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/outbound_requests.dart';
import '../support/update_ui_harness.dart';

/// Usage: the user turns off {'Check for updates'}
Future<void> theUserTurnsOff(WidgetTester tester, String param1) async {
  final recorder = updateOutbound = OutboundRecorder();
  addTearDown(recorder.install());
  // The start-up check ran with no scripted answer left to give: it failed
  // quietly, and the count below starts after it.
  final rig = await startUpdateApp(
    tester,
    script: const [],
    location: AppRoutes.settings,
  );
  updateRequestsBefore = rig.transport.requests.length;
  await showUpdateRows(tester);
  expect(find.text(param1), findsOneWidget);
  await tester.tap(find.byKey(updateSwitchKey));
  await tester.pumpAndSettle();
  expect(rig.settings.values[UpdateControlKeys.enabled], 'false');
}
