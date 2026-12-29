import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the book is open with Cover showing, and then a dialog lies over the text
Future<void> theBookIsOpenWithCoverShowingAndThenADialogLiesOverTheText(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  await tab.pause(tester);
  expect(tab.message(tester), isNull);
  tab.openDialog(tester);
  tab.follow.shownNotifier.value = true;
  await tab.settle(tester);
  expect(tab.message(tester), isNull);
  expect(await tab.choice(tester), ListeningChoice.unasked);
}
