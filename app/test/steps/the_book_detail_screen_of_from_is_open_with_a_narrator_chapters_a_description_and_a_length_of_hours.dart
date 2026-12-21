import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Dracula'} from {'Mock Store'} is open with a narrator {'Alex Clarke'}, {24} chapters, a description and a length of {12} hours
Future<void>
theBookDetailScreenOfFromIsOpenWithANarratorChaptersADescriptionAndALengthOfHours(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  num param4,
  num param5,
) async {
  await openBookDetail(
    tester,
    title: param1,
    source: param2,
    narrators: [param3],
    durationSeconds: param5.toInt() * 3600,
    description: scenarioDescription,
    chapters: scenarioChapters(param4.toInt()),
  );
}
