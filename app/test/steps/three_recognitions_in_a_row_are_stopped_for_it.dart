import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: three recognitions in a row are stopped for it
Future<void> threeRecognitionsInARowAreStoppedForIt(WidgetTester tester) async {
  final tab = listeningTab;
  final before = tab.recogniser.requests.length;
  for (var i = 1; i <= 3; i++) {
    await tab.tap(tester, findMyPlaceKey);
    // No tap listens twice.
    expect(tab.recogniser.requests, hasLength(before + i));
    if (i < 3) {
      expect(
        tab.message(tester),
        listeningProblemText(ListeningProblem.recognitionFailed),
      );
    }
  }
}
