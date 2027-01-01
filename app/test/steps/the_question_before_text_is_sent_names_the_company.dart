import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// Usage: the question before text is sent names the company
Future<void> theQuestionBeforeTextIsSentNamesTheCompany(
  WidgetTester tester,
) async {
  expect(find.byKey(aiConsentSheetKey), findsOneWidget);
  expect(find.text('Send text to ${AiCompany.openAi.name}?'), findsOneWidget);
  Finder inSheet(String text) => find.descendant(
    of: find.byKey(aiConsentSheetKey),
    matching: find.text(text),
  );
  expect(inSheet(AiCompany.openAi.name), findsOneWidget);
  expect(inSheet(AiCompany.openAi.address.origin), findsOneWidget);
  expect(inSheet(aiConsentCompany), findsOneWidget);
}
