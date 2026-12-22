import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the text reflows immediately
Future<void> theTextReflowsImmediately(WidgetTester tester) async {
  final now = tester.getSize(
    find.textContaining('C1P6', findRichText: true).first,
  );
  expect(now, isNot(readerScenario.paragraphSize));
  expect(now.height, greaterThan(readerScenario.paragraphSize!.height));
}
