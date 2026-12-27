import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: {'Find my place'} does not find the place
Future<void> doesNotFindThePlace(WidgetTester tester, String param1) async {
  final tab = await openListeningTab(tester);
  tab.narrator = (_, _) => null;
  await tab.tapText(tester, param1);
}
