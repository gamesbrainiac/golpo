import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} at {42} percent of {300} MB with a steady rate
///
/// The rate is the one that leaves 12 minutes: 20 seconds of it are streamed
/// once the tab is open, ending at the given percent.
Future<void> theDownloadsTabShowsAtPercentOfMbWithASteadyRate(
  WidgetTester tester,
  String param1,
  num param2,
  num param3,
) async {
  final s = downloadsScenario;
  final base = s.item(param1, percent: param2.toInt(), totalMb: param3.toInt());
  const minutesLeft = 12;
  final rate = (base.totalBytes - base.bytesDone) ~/ (minutesLeft * 60);
  s.titleOnScreen = param1;
  s.afterOpen.add(
    (tester) => s.stream(tester, base, seconds: 20, bytesPerSecond: rate + 1),
  );
}
