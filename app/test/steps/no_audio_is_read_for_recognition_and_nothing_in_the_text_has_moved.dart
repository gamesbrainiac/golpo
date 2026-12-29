import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: no audio is read for recognition and nothing in the text has moved
Future<void> noAudioIsReadForRecognitionAndNothingInTheTextHasMoved(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.recogniser.requests, isEmpty);
  tab.expectNothingMoved(tester);
  expect(markedText(tester), isNull);
}
