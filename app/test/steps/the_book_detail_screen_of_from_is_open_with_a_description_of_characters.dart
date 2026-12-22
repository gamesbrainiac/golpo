import 'package:flutter_test/flutter_test.dart';

import '../support/book_a11y_harness.dart';
import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Dracula'} from {'Mock Store'} is open with a description of {5000} characters
Future<void> theBookDetailScreenOfFromIsOpenWithADescriptionOfCharacters(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) async {
  await openBookDetail(
    tester,
    title: param1,
    source: param2,
    description: descriptionOfLength(param3.toInt()),
  );
}
