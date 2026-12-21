import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the sources sheet is open with {'Mock Store'} included
Future<void> theSourcesSheetIsOpenWithIncluded(
  WidgetTester tester,
  String param1,
) async {
  addSearchPlugin(param1);
  await openSourcesSheet(tester);
}
