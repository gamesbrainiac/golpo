import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_section.dart';

import '../support/listening_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it is on, without a download question
Future<void> itIsOnWithoutADownloadQuestion(WidgetTester tester) async {
  expect(listeningSwitchIsOn(tester), isTrue);
  expect(find.byKey(listeningDownloadYesKey), findsNothing);
  expect(find.byKey(listeningStatusKey), findsNothing);
  expect(testRecogniser.prepared, isEmpty);
  // Stored on this device: the Text tab and the service read it.
  expect(appContainer(tester).read(listeningEnabledProvider), isTrue);
}
