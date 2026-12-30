import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';

import '../support/ai_server_harness.dart';
import 'the_user_asks_for_a_summary_for_the_first_time_with_this_address.dart';

/// Usage: no text is sent until the user has agreed
Future<void> noTextIsSentUntilTheUserHasAgreed(WidgetTester tester) async {
  final lab = await aiServerLab(tester);
  expect(find.text(homeOrigin), findsOneWidget);
  expect(find.text(aiConsentSent), findsOneWidget);
  expect(find.text(aiConsentNotSent), findsOneWidget);
  // A no sends nothing, and the next request asks again.
  await tapAi(tester, aiConsentNoKey);
  await askForASummary(tester);
  expect(find.byKey(aiConsentSheetKey), findsOneWidget);
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  expect(lab.connected, isEmpty);
  // A yes sends it.
  await tapAi(tester, aiConsentYesKey);
  await untilAi(tester, () => lab.seen.isNotEmpty);
  expect(lab.seen.single.path, '/v1/chat/completions');
  expect(lab.seen.single.body, contains('Chapter 1.'));
}
