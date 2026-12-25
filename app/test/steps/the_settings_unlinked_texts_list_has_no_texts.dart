import 'package:flutter_test/flutter_test.dart';

import '../support/unlinked_texts_harness.dart';

/// Usage: the Settings, Unlinked texts list has no texts
Future<void> theSettingsUnlinkedTextsListHasNoTexts(WidgetTester tester) async {
  unlinkedScenario.port.setTexts([]);
}
