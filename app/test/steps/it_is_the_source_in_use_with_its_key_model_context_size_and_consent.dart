import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';

import '../support/ai_server_harness.dart';
import '../support/player_ui_harness.dart' show appContainer;

/// Usage: it is the source in use, with its key, model, context size and consent
Future<void> itIsTheSourceInUseWithItsKeyModelContextSizeAndConsent(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester);
  final setup = appContainer(tester).read(aiServerProvider).value!;
  expect(setup.sources.single, same(setup.inUse));
  expect(setup.address!.origin, homeOrigin);
  expect((setup.hasToken, setup.hasConsent), (true, true));
  expect(setup.model!.name, 'gemma4:12b');
  expect(setup.model!.contextTokens, 16384);
  // The page is the one the user knows, and nothing was asked or sent.
  expect(find.text(aiServerTokenSaved), findsOneWidget);
  expect(find.text('16,384 tokens'), findsOneWidget);
  expect(lab.connected, isEmpty);
  // The key that is sent is the one of before.
  await testAiConnection(tester);
  expect(lab.seen.single.authorization, 'Bearer $secretToken');
  expect(find.byKey(aiServerModelKey), findsOneWidget);
}
