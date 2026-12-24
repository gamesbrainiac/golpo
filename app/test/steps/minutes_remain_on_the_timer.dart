import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: {5} minutes remain on the timer
///
/// The running timer (started for 15 minutes when none runs) is moved on
/// until that many minutes are left.
Future<void> minutesRemainOnTheTimer(WidgetTester tester, num param1) async {
  final timer = await timerWithLeft(tester, Duration(minutes: param1.toInt()));
  expect(timer.remaining, Duration(minutes: param1.toInt()));
}
