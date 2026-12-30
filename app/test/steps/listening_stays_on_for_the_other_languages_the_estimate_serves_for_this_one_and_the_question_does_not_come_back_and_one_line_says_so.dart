import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: listening stays on for the other languages, the estimate serves for this one and the question does not come back, and one line says so
Future<void>
listeningStaysOnForTheOtherLanguagesTheEstimateServesForThisOneAndTheQuestionDoesNotComeBackAndOneLineSaysSo(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(
    tab.message(tester),
    listeningLanguageDeclined(SearchStrings.languageName('en') ?? 'en'),
  );
  expect(await tab.choice(tester), ListeningChoice.on);
  expect(tab.recogniser.prepared, isEmpty);
  await tab.letMessageGo(tester);
  await tab.pause(tester);
  await tab.play(tester);
  expect(find.byKey(languageDataYesKey), findsNothing);
  expect(find.byKey(followIndicatorKey), findsOneWidget);
}
