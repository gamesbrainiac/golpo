import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';

import '../support/ai_server_harness.dart';

/// Usage: Golpo is updated with a server already set up
Future<void> golpoIsUpdatedWithAServerAlreadySetUp(WidgetTester tester) async {
  final lab = await aiServerLab(tester);
  await seedAiServer(lab.store);
  await SecureAiServerStore.before(lab.store).writeContextTokens(16384);
  await openAiServerScreen(tester, lab);
}
