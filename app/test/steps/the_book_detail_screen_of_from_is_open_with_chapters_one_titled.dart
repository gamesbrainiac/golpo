import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'War and Peace'} from {'Mock Store'} is open with {400} chapters, one titled {'<b>Book One</b>'}
Future<void> theBookDetailScreenOfFromIsOpenWithChaptersOneTitled(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
  String param4,
) async {
  await openBookDetail(
    tester,
    title: param1,
    source: param2,
    chapters: scenarioChapters(param3.toInt(), first: param4),
  );
}
