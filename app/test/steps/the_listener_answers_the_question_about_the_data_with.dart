import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener answers the question about the data with {'Not now'}
Future<void> theListenerAnswersTheQuestionAboutTheDataWith(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, 'Not now');
  await listeningTab.tap(tester, languageDataNoKey);
}
