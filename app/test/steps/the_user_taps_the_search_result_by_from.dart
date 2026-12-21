import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: the user taps the search result {'Dracula'} by {'Bram Stoker'} from {'Mock Store'}
Future<void> theUserTapsTheSearchResultByFrom(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  bookScenario.details ??= draculaDetails(
    id: '${pluginScenario.plugin(param3).id}-0',
    title: param1,
  );
  await openBookFromSearch(tester, source: param3);
}
