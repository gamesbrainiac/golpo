import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';

import '../support/ai_server_harness.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: Golpo asks, and the page for a new source opens only after the listener chose to leave
Future<void>
golpoAsksAndThePageForANewSourceOpensOnlyAfterTheListenerChoseToLeave(
  WidgetTester tester,
) async {
  await answerUnsaved(tester, leave: false);
  expect(find.byType(AiSourceScreen), findsNothing);
  expectTyped(tester, address: typedAddress);
  await tapAi(tester, aiSourceAddKey);
  await answerUnsaved(tester, leave: true);
  expect(find.byType(AiSourceScreen), findsOneWidget);
  await goBackInSystem(tester);
  expectTyped(tester, address: homeAddress);
}
