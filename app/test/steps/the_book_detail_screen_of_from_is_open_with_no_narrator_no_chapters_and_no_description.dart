import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Bare Tale'} from {'Mock Store'} is open with no narrator, no chapters and no description
Future<void>
theBookDetailScreenOfFromIsOpenWithNoNarratorNoChaptersAndNoDescription(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await openBookDetail(tester, title: param1, source: param2);
}
