import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user sets the auto-activate window to 21:00 to 05:00 with {45} minutes
///
/// Switches the window on, sets both times in the platform time picker
/// (typed, 12 hour clock of the test device) and the length in the minutes
/// entry, all on the playback settings screen.
Future<void> theUserSetsTheAutoactivateWindowTo2100To0500WithMinutes(
  WidgetTester tester,
  num param1,
) async {
  await openPlaybackSettings(tester);
  Future<void> tapRow(Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  await tapRow(sleepAutoSwitchKey);

  Future<void> setHour(Key row, int hour12) async {
    await tapRow(row);
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '$hour12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  // 21:00 is 9 PM and 05:00 is 5 AM; the defaults 10 PM and 6 AM already
  // carry the right half of the day.
  await setHour(sleepAutoStartRowKey, 9);
  await setHour(sleepAutoEndRowKey, 5);

  await tapRow(sleepAutoDurationRowKey);
  await tester.enterText(
    find.byKey(sleepAutoDurationFieldKey),
    '${param1.toInt()}',
  );
  await tester.tap(find.byKey(sleepAutoDurationOkKey));
  await tester.pumpAndSettle();
}
