import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user activates {'Clear search'}
Future<void> theUserActivates(WidgetTester tester, String param1) async {
  await tester.tap(find.byTooltip(param1));
  await settleSearch(tester);
}
