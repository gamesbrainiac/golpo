import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the user taps the paragraph
Future<void> theUserTapsTheParagraph(WidgetTester tester) async {
  await tester.tap(find.textContaining('C0P1', findRichText: true));
  await readerScenario.open.settle(tester);
}
