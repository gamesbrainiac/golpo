import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';

import '../support/recap_harness.dart';

/// Usage: no summary is offered and the user is told that a text is needed
Future<void> noSummaryIsOfferedAndTheUserIsToldThatATextIsNeeded(
  WidgetTester tester,
) async {
  expect(
    recapWords(tester, recapMessageKey),
    allOf(contains('text of the book'), contains('has none')),
  );
  expect(find.byKey(recapStepKey(RecapStep.bookDetails)), findsOneWidget);
  for (final key in [recapWriteKey, recapNameKey, recapListKey]) {
    expect(find.byKey(key), findsNothing);
  }
  expect(recapWorld.asked, isEmpty);
}
