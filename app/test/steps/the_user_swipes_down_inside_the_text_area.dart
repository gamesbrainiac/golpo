import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/player_text_harness.dart';

/// Usage: the user swipes down inside the text area
Future<void> theUserSwipesDownInsideTheTextArea(WidgetTester tester) async {
  playerTextScenario.scrollBefore = readerScroll(tester);
  await tester.fling(find.byType(ReaderView), const Offset(0, 200), 2000);
  await settleText(tester);
}
