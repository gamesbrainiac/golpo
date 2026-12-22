import 'package:flutter_test/flutter_test.dart';

import '../support/unlinked_texts_harness.dart';

/// Usage: the Unlinked texts list opens
Future<void> theUnlinkedTextsListOpens(WidgetTester tester) async {
  await openUnlinkedTexts(tester);
}
