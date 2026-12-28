import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the text is following the audio
Future<void> theTextIsFollowingTheAudio(WidgetTester tester) async {
  expect((await openListeningTab(tester)).following, isTrue);
}
