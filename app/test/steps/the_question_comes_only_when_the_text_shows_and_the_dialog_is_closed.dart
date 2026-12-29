import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the question comes only when the text shows and the dialog is closed
Future<void> theQuestionComesOnlyWhenTheTextShowsAndTheDialogIsClosed(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.message(tester), isNull);
  tab.closeDialog(tester);
  await tab.settle(tester);
  expect(tab.message(tester), listeningOffer);
}
