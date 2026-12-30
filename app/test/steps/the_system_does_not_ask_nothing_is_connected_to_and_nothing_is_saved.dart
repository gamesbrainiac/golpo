import 'package:flutter_test/flutter_test.dart';

import '../support/ai_server_harness.dart';

/// Usage: the system does not ask, nothing is connected to and nothing is saved
Future<void> theSystemDoesNotAskNothingIsConnectedToAndNothingIsSaved(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  expect(lab.network.requests, 0);
  expect(lab.connected, isEmpty);
  expect(lab.store.items, isEmpty);
}
