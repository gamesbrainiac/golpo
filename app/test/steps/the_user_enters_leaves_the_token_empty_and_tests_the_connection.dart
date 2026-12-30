import 'package:flutter_test/flutter_test.dart';

import '../support/ai_server_harness.dart';

/// Usage: the user enters {'http://192.168.1.20:11434/v1'}, leaves the token empty and tests the connection
Future<void> theUserEntersLeavesTheTokenEmptyAndTestsTheConnection(
  WidgetTester tester,
  String param1,
) async {
  final lab = await aiServerLab(tester);
  await openAiServerScreen(tester, lab);
  await testAiConnection(tester, address: param1);
  expect(lab.connected, ['192.168.1.20:11434']);
  expect(lab.seen.single.path, '/v1/models');
  expect(lab.seen.single.authorization, isNull);
}
