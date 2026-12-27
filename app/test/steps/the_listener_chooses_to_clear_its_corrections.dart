import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';

import '../support/clear_corrections_harness.dart';

/// Usage: the listener chooses to clear its corrections
Future<void> theListenerChoosesToClearItsCorrections(
  WidgetTester tester,
) async {
  await tapParagraph(tester, clearRig, 1, 5);
  await chooseAction(tester, clearRig, readerClearChapterKey);
}
