import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is on, the question is gone and the place is found, without a further question
Future<void>
theSwitchIsOnTheQuestionIsGoneAndThePlaceIsFoundWithoutAFurtherQuestion(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(await tab.choice(tester), ListeningChoice.on);
  expect(find.byKey(listeningQuestionKey), findsNothing);
  // The answer opened the text for listening: nobody had to press anything.
  expect(await tab.heard(tester, 1), hasLength(1));
  expect(tab.recogniser.prepared, isEmpty);
  expect(tab.seen.toSet(), hasLength(1), reason: 'only the question');
}
