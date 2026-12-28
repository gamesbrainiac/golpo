import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: every line stands where it stood, nothing is drawn beside the text and only the found place was announced
Future<void>
everyLineStandsWhereItStoodNothingIsDrawnBesideTheTextAndOnlyTheFoundPlaceWasAnnounced(
  WidgetTester tester,
) async {
  List<Rect> texts() => [
    for (final e in find.byType(RichText).evaluate())
      tester.getRect(find.byElementPredicate((x) => identical(x, e))),
  ];
  final marked = texts();
  expectNothingBesideText(tester);
  await listeningTab.let(tester, const Duration(milliseconds: 3400));
  expect(markedText(tester), isNull);
  expect(texts(), marked);
  expect(listeningTab.follow.rig.said.where((s) => s != listeningNowLabel), [
    placeFoundLabel,
  ]);
}
