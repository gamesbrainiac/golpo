import 'package:flutter_test/flutter_test.dart';

import '../support/unlinked_texts_harness.dart';

/// Usage: the Settings, Storage, Unlinked texts list has no texts
Future<void> theSettingsStorageUnlinkedTextsListHasNoTexts(
  WidgetTester tester,
) async {
  unlinkedScenario.port.setTexts([]);
}
