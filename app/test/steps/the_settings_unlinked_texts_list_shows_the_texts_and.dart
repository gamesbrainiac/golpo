import 'package:flutter_test/flutter_test.dart';

import '../support/unlinked_texts_harness.dart';

/// Usage: the Settings, Unlinked texts list shows the texts {'Dracula'} and {'Emma'}
Future<void> theSettingsUnlinkedTextsListShowsTheTextsAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  unlinkedScenario.port.setTexts([
    unlinkedTextTitled(param1),
    unlinkedTextTitled(param2),
  ]);
  await openUnlinkedTexts(tester);
}
