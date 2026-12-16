import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the picker lists {'Kitchen'}
Future<void> thePickerLists(WidgetTester tester, String param1) async {
  testPlayer.cast.addDevice(kitchen);
  await openPlayOnPicker(tester);
  expectRow(param1, OutputKind.cast, current: false);
}
