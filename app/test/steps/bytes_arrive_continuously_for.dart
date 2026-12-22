import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: bytes arrive continuously for {'Dracula'}
///
/// Once the tab is open, a byte count arrives every 50 ms for 5 seconds; the
/// scenario counts the updates the tab is given to draw.
Future<void> bytesArriveContinuouslyFor(
  WidgetTester tester,
  String param1,
) async {
  final s = downloadsScenario;
  final base = s.item(param1, percent: 10);
  s.titleOnScreen = param1;
  s.controller.set([base]);
  s.afterOpen.add((tester) async {
    s.countVisibleUpdates(tester);
    for (var i = 1; i <= 100; i++) {
      s.clock.advance(const Duration(milliseconds: 50));
      s.controller.set([s.moved(base, base.bytesDone + i * 100000)]);
      await tester.pump();
    }
  });
}
