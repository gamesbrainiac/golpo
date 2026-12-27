import 'package:flutter_test/flutter_test.dart';

import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: no audio is read for recognition and {'Find my place'} is not shown
Future<void> noAudioIsReadForRecognitionAndIsNotShown(
  WidgetTester tester,
  String param1,
) async {
  expect(listeningTab.recogniser.requests, isEmpty);
  expect(find.byKey(findMyPlaceKey), findsNothing);
}
