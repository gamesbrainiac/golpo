import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: Android with {'Dracula'} at {42} percent, {210} MB of {500} MB, {12} minutes left and {2} queued
///
/// The queue the bridge reads: the title transferring at a steady rate (so
/// the time left is measured, not given) and the queued titles behind it.
Future<void> androidWithAtPercentMbOfMbMinutesLeftAndQueued(
  WidgetTester tester,
  String param1,
  num param2,
  num param3,
  num param4,
  num param5,
  num param6,
) async {
  final item = await progressNotificationWorld.titleAt(
    tester,
    title: param1,
    doneMb: param3.toInt(),
    totalMb: param4.toInt(),
    minutesLeft: param5.toInt(),
    queued: param6.toInt(),
  );
  expect(item.percent, param2.toInt());
}
