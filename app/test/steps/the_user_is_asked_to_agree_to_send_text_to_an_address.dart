import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';

import '../support/ai_server_harness.dart';

/// Usage: the user is asked to agree to send text to an address
Future<void> theUserIsAskedToAgreeToSendTextToAnAddress(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  await seedAiServer(
    lab.store,
    address: 'https://ai.example/v1',
    consent: false,
  );
  await openAiServerScreen(tester, lab);
  await tapAi(tester, aiServerConsentShowKey);
}
