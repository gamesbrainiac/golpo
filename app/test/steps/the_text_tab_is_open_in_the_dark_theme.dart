import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_text_harness.dart';

/// Usage: the Text tab is open in the dark theme
Future<void> theTextTabIsOpenInTheDarkTheme(WidgetTester tester) async {
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  playerTextScenario.linked = true;
  await openPlayerWithText(tester);
  await tapTab(tester, playerTabTextKey);
  playerTextScenario.stylesBefore = readerStylesNow(tester);
}
