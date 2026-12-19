import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: the user taps cancel
///
/// Opens the sleep timer sheet from the player and taps Cancel timer.
Future<void> theUserTapsCancel(WidgetTester tester) async {
  await openSleepSheet(tester);
  await tester.tap(find.byKey(sleepCancelKey));
  await tester.pumpAndSettle();
}
