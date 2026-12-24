import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';

/// Usage: the switch {'Download progress'} is off
///
/// A download notification type's switch, turned off in the settings store
/// before anything posts.
Future<void> theSwitchIsOff(WidgetTester tester, String param1) async {
  final switches = await appDownloadSwitches(tester);
  await switches.setOn(downloadTypeNamed(param1), on: false);
}
