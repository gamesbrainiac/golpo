import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';

/// Usage: a {'Sleep timer'} switch is shown, on by default
///
/// Generic: [param1] is the start of the switch's spoken label.
Future<void> aSwitchIsShownOnByDefault(
  WidgetTester tester,
  String param1,
) async {
  final found = notificationSwitch(tester, param1);
  expect(found.on, isTrue, reason: '$param1 switch is on by default');
}
