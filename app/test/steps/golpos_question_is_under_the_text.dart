import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: Golpo's question is under the text
Future<void> golposQuestionIsUnderTheText(WidgetTester tester) async {
  final tab = await openListeningTab(tester, on: null);
  expect(tab.message(tester), listeningOffer);
}
