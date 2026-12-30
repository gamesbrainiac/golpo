import 'package:flutter/widgets.dart' show EditableText, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/ai_server_harness.dart';

/// Usage: the user is told so, and the message does not contain the token
Future<void> theUserIsToldSoAndTheMessageDoesNotContainTheToken(
  WidgetTester tester,
) async {
  final message = tester.widget<Text>(find.byKey(aiServerMessageKey)).data;
  expect(message, aiServerFailureText(AiServerFailure.tokenRefused));
  expect(find.textContaining(secretToken), findsNothing);
  for (final field in tester.widgetList<EditableText>(
    find.byType(EditableText),
  )) {
    expect(field.controller.text, isNot(contains(secretToken)));
  }
}
