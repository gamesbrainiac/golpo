import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader is on and audio plays on {'AirPods Pro'}
///
/// The device is a Bluetooth one, as the scenario's next steps name it.
Future<void> aScreenReaderIsOnAndAudioPlaysOn(
  WidgetTester tester,
  String name,
) async {
  ensureScreenReader(tester);
  testPlayer.routes.route = OutputRoute(kind: OutputKind.bluetooth, name: name);
}
