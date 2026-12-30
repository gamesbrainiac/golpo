import 'package:flutter/widgets.dart' show Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// Usage: the user is told that Golpo may not reach the home network, with a way to the system settings
Future<void>
theUserIsToldThatGolpoMayNotReachTheHomeNetworkWithAWayToTheSystemSettings(
  WidgetTester tester,
) async {
  final message = tester.widget<Text>(find.byKey(aiServerMessageKey)).data;
  expect(message, aiServerFailureText(AiServerFailure.localNetworkRefused));
  expect(message, isNot(contains('found')));
  expect(find.byKey(aiServerSystemSettingsKey), findsOneWidget);
}
