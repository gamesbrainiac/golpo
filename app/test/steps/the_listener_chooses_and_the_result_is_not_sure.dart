import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener chooses {'Find my place'} and the result is not sure
Future<void> theListenerChoosesAndTheResultIsNotSure(
  WidgetTester tester,
  String param1,
) async {
  final tab = listeningTabOrNull ?? await openListeningTab(tester);
  tab.narrator = (_, _) => null;
  await tab.tapText(tester, param1);
}
