import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the text stays where the listener scrolled to
Future<void> theTextStaysWhereTheListenerScrolledTo(WidgetTester tester) async {
  final tab = listeningTab;
  expect(tab.following, isFalse);
  expect(tab.follow.controller.location, tab.follow.marked);
}
