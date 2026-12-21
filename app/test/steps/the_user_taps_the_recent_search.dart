import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_recents.dart';

import '../support/search_harness.dart';

/// Usage: the user taps the recent search {'dracula'}
Future<void> theUserTapsTheRecentSearch(
  WidgetTester tester,
  String param1,
) async {
  await tester.tap(find.byKey(recentSearchKey(param1)));
  await settleSearch(tester);
}
