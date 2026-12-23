import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';

import '../support/auto_scroll_harness.dart';
import '../support/follow_harness.dart';

/// Usage: {'Listen from about here'} is not offered
///
/// Taps a paragraph of the text chapter in view and looks at the sheet.
Future<void> isNotOffered(WidgetTester tester, String action) async {
  final f = followScenario;
  expect(action, listenFromHereLabel);
  final chapter = f.controller.location!.chapterIndex;
  await tester.tap(find.textContaining('C${chapter}P1 ', findRichText: true));
  await f.settle(tester);
  expect(find.byKey(readerHearingThisKey), findsOneWidget);
  expect(find.byKey(readerListenFromHereKey), findsNothing);
  expect(find.text(listenFromHereLabel), findsNothing);
}
