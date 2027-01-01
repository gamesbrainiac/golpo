import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../support/ai_company_harness.dart';
import '../support/ai_server_harness.dart';
import 'the_user_chooses_a_company_and_enters_a_key.dart' show companyKey;

/// Usage: the user switches from a company with a key to another provider
Future<void> theUserSwitchesFromACompanyWithAKeyToAnotherProvider(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  final company = scenarioCompany = FakeCompany(['llama-3.3']);
  addTearDown(() => scenarioCompany = null);
  lab.connectorOverride = company.connect;
  await seedAiServer(
    lab.store,
    address: AiCompany.openAi.baseAddress,
    token: companyKey,
    model: 'gpt-5-mini',
  );
  await openAiServerScreen(tester, lab);
  await tapAi(tester, aiSourceAddKey);
  await tapAi(tester, aiServerProviderKey(AiCompany.groq));
  // The new one without a key first: nothing of the other may be used for it.
  await tapAi(tester, aiServerTestKey);
  expect(company.calls, isEmpty);
  await testAiConnection(tester, token: 'gsk-other-key');
  await tapAi(tester, aiModelOptionKey('llama-3.3'));
  await tapAi(tester, aiServerBackKey);
  final other = tester
      .widgetList<RadioListTile<String>>(find.byType(RadioListTile<String>))
      .map((tile) => tile.value)
      .singleWhere((id) => id != firstAiSourceId);
  await tapAi(tester, aiSourceKey(other));
}
