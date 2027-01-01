import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';

import '../support/ai_server_harness.dart' show secretToken;
import '../support/ai_sources_world.dart';
import '../support/recap_harness.dart';

/// Usage: the next summary of any book is made with it, and the first one keeps its key
Future<void> theNextSummaryOfAnyBookIsMadeWithItAndTheFirstOneKeepsItsKey(
  WidgetTester tester,
) async {
  await openRecapTab(tester);
  await tapRecap(tester, recapChapterKey(1));
  expect(recapWords(tester, recapLabelKey), contains('qwen3.5:4b'));
  expect(recapWorld.sentTo, isNotEmpty);
  for (final sent in recapWorld.sentTo) {
    expect(sent.origin, otherSourceOrigin);
    expect(sent.authorization, 'Bearer other-key-4712');
  }
  // The summary of the first source is still there, with its model.
  await tapRecap(tester, recapBackKey);
  final sent = recapWorld.sentTo.length;
  await tapRecap(tester, recapChapterKey(0));
  expect(recapWords(tester, recapLabelKey), contains('gemma4:12b'));
  expect(recapWorld.sentTo, hasLength(sent));
  expect(
    await SecureAiServerStore(recapWorld.secure, firstAiSourceId).readToken(),
    contains(secretToken),
  );
}
