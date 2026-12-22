import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the reader jumps to the note
Future<void> theReaderJumpsToTheNote(WidgetTester tester) async {
  final here = readerScenario.open.controller.location!;
  expect(here.chapterIndex, 1);
  expect(here.blockIndex, 5);
  expect(find.textContaining('NOTE-SEVEN', findRichText: true), findsOneWidget);
}
