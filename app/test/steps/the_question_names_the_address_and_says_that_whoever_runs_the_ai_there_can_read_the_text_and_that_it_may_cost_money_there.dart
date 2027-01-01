import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';

/// Usage: the question names the address and says that whoever runs the AI there can read the text and that it may cost money there
Future<void>
theQuestionNamesTheAddressAndSaysThatWhoeverRunsTheAiThereCanReadTheTextAndThatItMayCostMoneyThere(
  WidgetTester tester,
) async {
  Finder inSheet(String text) => find.descendant(
    of: find.byKey(aiConsentSheetKey),
    matching: find.textContaining(text),
  );
  expect(inSheet('https://ai.example'), findsOneWidget);
  expect(inSheet(aiConsentWhoReads), findsOneWidget);
  expect(aiConsentWhoReads, contains('Whoever runs the AI there can read'));
  expect(aiConsentWhoReads, contains('charge you'));
}
