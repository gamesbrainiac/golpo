import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab is open and no plugin is enabled for search
Future<void> theSearchTabIsOpenAndNoPluginIsEnabledForSearch(
  WidgetTester tester,
) async {
  await openSearchTab(tester);
}
