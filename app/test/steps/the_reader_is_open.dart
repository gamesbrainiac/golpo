import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';

import '../support/follow_harness.dart';

/// Usage: the reader is open
Future<void> theReaderIsOpen(WidgetTester tester) async {
  expect(followScenario, isNotNull);
  expect(find.byKey(readerChapterTitleKey), findsOneWidget);
}
