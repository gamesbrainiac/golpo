import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:golpo/features/player/playback_settings_screen.dart';

import '../support/player_ui_harness.dart';

/// Usage: the values are shown after a restart
///
/// Reopens the playback settings of the fresh app and reads the auto-activate
/// window as the scenario set it: on, 21:00 to 05:00, 45 minutes (the test
/// device shows a 12 hour clock).
Future<void> theValuesAreShownAfterARestart(WidgetTester tester) async {
  await openPlaybackSettings(tester);
  String label(Key key) => tester.getSemantics(find.byKey(key)).label;
  expect(spokenText(nodeOf(tester, sleepAutoSwitchKey)), contains(', on'));
  expect(label(sleepAutoStartRowKey), 'From, 9:00 PM');
  expect(label(sleepAutoEndRowKey), 'Until, 5:00 AM');
  expect(label(sleepAutoDurationRowKey), 'Timer length, 45 minutes');
}
