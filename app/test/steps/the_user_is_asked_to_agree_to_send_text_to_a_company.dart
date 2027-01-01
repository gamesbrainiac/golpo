import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/ai_server_harness.dart';

/// Usage: the user is asked to agree to send text to a company
Future<void> theUserIsAskedToAgreeToSendTextToACompany(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  await seedAiServer(
    lab.store,
    address: AiCompany.openAi.baseAddress,
    consent: false,
  );
  await openAiServerScreen(tester, lab);
  await tapAi(tester, aiServerConsentShowKey);
}
