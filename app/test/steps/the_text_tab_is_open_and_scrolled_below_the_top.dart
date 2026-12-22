import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/player_text_harness.dart';

/// Usage: the Text tab is open and scrolled below the top
Future<void> theTextTabIsOpenAndScrolledBelowTheTop(WidgetTester tester) async {
  playerTextScenario.linked = true;
  await openPlayerWithText(tester);
  await tapTab(tester, playerTabTextKey);
  await tester.fling(find.byType(ReaderView), const Offset(0, -400), 1500);
  await settleText(tester);
  expect(readerScroll(tester), greaterThan(0));
}
