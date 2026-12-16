import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: iOS and the picker is open
Future<void> iosAndThePickerIsOpen(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.ios;
  await openPlayOnPicker(tester);
}
