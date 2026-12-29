import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener plays and the result is not sure
Future<void> theListenerPlaysAndTheResultIsNotSure(WidgetTester tester) async {
  final tab = listeningTab;
  tab.narrator = (_, _) => null;
  await tab.play(tester);
  expect(tab.recogniser.requests, hasLength(1));
}
