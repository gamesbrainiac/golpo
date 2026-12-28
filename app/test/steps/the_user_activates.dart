import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user activates {'Clear search'}
Future<void> theUserActivates(WidgetTester tester, String param1) async {
  final tooltip = find.byTooltip(param1);
  await tester.tap(tooltip.evaluate().isEmpty ? find.text(param1) : tooltip);
  await settleSearch(tester);
}
