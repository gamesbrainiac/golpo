import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';

import '../support/ai_server_harness.dart';

/// Usage: Golpo explains why before the system asks and before anything is connected to
Future<void> golpoExplainsWhyBeforeTheSystemAsksAndBeforeAnythingIsConnectedTo(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  expect(find.text(aiLocalNetworkTitle), findsOneWidget);
  expect(find.text(aiLocalNetworkLimits), findsOneWidget);
  expect(lab.network.requests, 0);
  expect(lab.connected, isEmpty);
  await answerAiExplanation(tester, aiLocalNetworkGoKey);
  expect(lab.network.requests, 1);
  expect(lab.connected, ['192.168.1.20:11434']);
}
