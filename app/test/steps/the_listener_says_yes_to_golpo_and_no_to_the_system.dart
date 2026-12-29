import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener says yes to Golpo and no to the system
Future<void> theListenerSaysYesToGolpoAndNoToTheSystem(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  tab.recogniser.supportAfterPrepare = SpeechSupport.permissionRefused;
  await tab.tap(tester, listeningOfferYesKey);
  expect(tab.recogniser.prepared, hasLength(1));
}
