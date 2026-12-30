import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the text of a book is shown
Future<void> theTextOfABookIsShown(WidgetTester tester) async {
  final tab = listeningTab;
  expect(tab.message(tester), isNull, reason: 'Cover is showing');
  tab.follow.shownNotifier.value = true;
  await tab.settle(tester);
}
