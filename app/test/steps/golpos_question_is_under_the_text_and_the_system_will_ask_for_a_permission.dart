import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: Golpo's question is under the text, and the system will ask for a permission
Future<void> golposQuestionIsUnderTheTextAndTheSystemWillAskForAPermission(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(
    tester,
    on: null,
    support: SpeechSupport.needsPermission,
  );
  expect(tab.message(tester), listeningOffer);
  expect(tab.recogniser.prepared, isEmpty);
}
