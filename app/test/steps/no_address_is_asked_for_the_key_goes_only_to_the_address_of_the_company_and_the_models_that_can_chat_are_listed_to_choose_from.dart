import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/ai_company_harness.dart';
import 'the_user_chooses_a_company_and_enters_a_key.dart' show companyKey;

/// Usage: no address is asked for, the key goes only to the address of the company, and the models that can chat are listed to choose from
Future<void>
noAddressIsAskedForTheKeyGoesOnlyToTheAddressOfTheCompanyAndTheModelsThatCanChatAreListedToChooseFrom(
  WidgetTester tester,
) async {
  expect(find.byKey(aiServerAddressKey), findsNothing);
  final call = scenarioCompany!.calls.single;
  expect(call.address, AiCompany.openAi.address);
  expect(call.address.isPlainHttp, isFalse);
  expect(call.authorization, 'Bearer $companyKey');
  expect(find.byKey(aiModelSheetKey), findsOneWidget);
  for (final chat in ['gpt-5-mini', 'gpt-4o']) {
    expect(find.byKey(aiModelOptionKey(chat)), findsOneWidget);
  }
  for (final other in ['text-embedding-3-small', 'whisper-1']) {
    expect(find.byKey(aiModelOptionKey(other)), findsNothing);
  }
}
