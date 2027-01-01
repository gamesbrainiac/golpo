import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/ai_company_harness.dart';
import '../support/ai_server_harness.dart';

const companyKey = 'sk-company-key-4711';

/// Usage: the user chooses a company and enters a key
Future<void> theUserChoosesACompanyAndEntersAKey(WidgetTester tester) async {
  final lab = await aiServerLab(tester);
  final company = scenarioCompany = FakeCompany([
    'gpt-5-mini',
    'text-embedding-3-small',
    'whisper-1',
    'gpt-4o',
  ]);
  addTearDown(() => scenarioCompany = null);
  lab.connectorOverride = company.connect;
  await openAiServerScreen(tester, lab);
  await tapAi(tester, aiServerProviderKey(AiCompany.openAi));
  await tester.enterText(find.byKey(aiServerTokenKey), companyKey);
  await tester.pumpAndSettle();
  await tapAi(tester, aiServerTestKey, settle: false);
  await tester.pump();
  await untilAi(tester, () => company.calls.isNotEmpty);
  await tester.pumpAndSettle();
}
