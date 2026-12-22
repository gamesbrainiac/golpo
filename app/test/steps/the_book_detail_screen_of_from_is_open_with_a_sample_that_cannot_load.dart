import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Dracula'} from {'Mock Store'} is open with a sample that cannot load
Future<void> theBookDetailScreenOfFromIsOpenWithASampleThatCannotLoad(
  WidgetTester tester,
  String param1,
  String param2,
) => openBookDetailWithSample(
  tester,
  title: param1,
  source: param2,
  sample: brokenSampleUrl,
  broken: true,
);
