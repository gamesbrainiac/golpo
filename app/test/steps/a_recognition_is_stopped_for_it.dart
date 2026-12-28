import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: a recognition is stopped for it
Future<void> aRecognitionIsStoppedForIt(WidgetTester tester) async {
  final tab = listeningTab;
  final before = tab.recogniser.requests.length;
  await tab.tap(tester, findMyPlaceKey);
  expect(tab.recogniser.requests, hasLength(before + 1));
}
