import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: Android and the picker is open
Future<void> androidAndThePickerIsOpen(WidgetTester tester) async {
  testPlayer.localOutputs.outputsNow = [phoneOutput(), airPodsOutput()];
  await openPlayOnPicker(tester);
}
