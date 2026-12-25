import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';

import '../support/player_ui_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: the sleep timer sheet opens
///
/// A timer is already running, so the sheet shows its Cancel control.
Future<void> theSleepTimerSheetOpens(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  (await appSleepTimer(tester)).startPreset(30);
  await tester.pump();
  await openSleepSheet(tester);
  expect(find.byKey(sleepCancelKey), findsOneWidget);
}
