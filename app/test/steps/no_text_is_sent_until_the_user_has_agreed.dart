import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';

import '../support/ai_server_harness.dart' show homeOrigin;
import '../support/recap_harness.dart';

/// Usage: no text is sent until the user has agreed
Future<void> noTextIsSentUntilTheUserHasAgreed(WidgetTester tester) async {
  final asked = recapWorld.asked;
  expect(find.text(homeOrigin), findsOneWidget);
  expect(find.text(aiConsentSent), findsOneWidget);
  expect(find.text(aiConsentNotSent), findsOneWidget);
  // A no sends nothing, and the next request asks again.
  await tapRecap(tester, aiConsentNoKey);
  expect(find.byKey(aiConsentSheetKey), findsNothing);
  expect(recapWords(tester, recapMessageKey), contains('Nothing was sent'));
  await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
  expect(find.byKey(aiConsentSheetKey), findsOneWidget);
  expect(asked, isEmpty);
  // A yes sends it.
  await tapRecap(tester, aiConsentYesKey);
  expect(asked, isNotEmpty);
  expect(find.textContaining('Jim Hawkins finds'), findsOneWidget);
}
