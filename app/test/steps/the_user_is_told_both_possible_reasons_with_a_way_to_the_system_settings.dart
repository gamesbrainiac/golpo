import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/widgets.dart' show Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// Usage: the user is told both possible reasons, with a way to the system settings
Future<void> theUserIsToldBothPossibleReasonsWithAWayToTheSystemSettings(
  WidgetTester tester,
) async {
  final message = tester.widget<Text>(find.byKey(aiServerMessageKey)).data;
  expect(
    message,
    '${aiServerFailureText(AiServerFailure.cannotConnect)} '
    '${aiLocalNetworkMaybe(defaultTargetPlatform)}',
  );
  expect(find.byKey(aiServerSystemSettingsKey), findsOneWidget);
}
