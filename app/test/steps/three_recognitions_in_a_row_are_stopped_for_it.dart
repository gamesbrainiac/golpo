import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: three recognitions in a row are stopped for it
Future<void> threeRecognitionsInARowAreStoppedForIt(WidgetTester tester) async {
  final tab = listeningTab;
  final before = tab.recogniser.requests.length;
  for (var i = 1; i <= 3; i++) {
    tab.follow.seekTo(listeningPositionMs + i * 60000);
    await (i.isOdd ? tab.pause(tester) : tab.play(tester));
    // None is tried twice.
    expect(tab.recogniser.requests, hasLength(before + i));
    if (i < 3) expect(tab.seen, isEmpty);
  }
}
