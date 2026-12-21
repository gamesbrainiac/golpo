import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_recents.dart';

import '../support/search_a11y_harness.dart';

/// Usage: a screen reader focuses the recent search {'dracula'}
Future<void> aScreenReaderFocusesTheRecentSearch(
  WidgetTester tester,
  String param1,
) async {
  focusOn(tester, find.byKey(recentSearchKey(param1)));
  searchA11y.actionNodes = [
    tester.getSemantics(find.byKey(recentSearchKey(param1))),
    tester.getSemantics(find.byKey(recentRemoveKey(param1))),
  ];
}
