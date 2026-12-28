import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/player_text_harness.dart';
import '../support/text_panel_checks.dart';

/// Usage: the user scrolls to the end of the text
Future<void> theUserScrollsToTheEndOfTheText(WidgetTester tester) async {
  await tester.drag(find.byType(ReaderView), const Offset(0, -120));
  await settleText(tester);
  textPanelScenario.textUnderPanel = textBehindPanel(tester);
  await scrollToTextEnd(tester);
}
