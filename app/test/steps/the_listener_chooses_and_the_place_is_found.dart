import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener chooses {'Find my place'} and the place is found
Future<void> theListenerChoosesAndThePlaceIsFound(
  WidgetTester tester,
  String param1,
) async {
  final tab = listeningTabOrNull ?? await openListeningTab(tester);
  final hear = tab.recogniser.answer!;
  tab.recogniser.answer = null;
  await tab.tapText(tester, param1);
  tab.recogniser.complete(await hear(tab.recogniser.requests.single));
  await tab.settle(tester);
}
