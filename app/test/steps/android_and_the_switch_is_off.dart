import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';

/// Usage: Android and the switch {'Download progress'} is off
///
/// The switch, turned off in the app's settings store; the Then step reads
/// it from there for the bridge.
Future<void> androidAndTheSwitchIsOff(
  WidgetTester tester,
  String param1,
) async {
  final switches = await appDownloadSwitches(tester);
  await switches.setOn(downloadTypeNamed(param1), on: false);
}
