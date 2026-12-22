import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} at {42} percent with {12} minutes left
///
/// The book is 300 MB; the rate that leaves the given minutes is streamed
/// for 20 seconds once the tab is open, ending at the given percent.
Future<void> theDownloadsTabShowsAtPercentWithMinutesLeft(
  WidgetTester tester,
  String param1,
  num param2,
  num param3,
) async {
  final s = downloadsScenario;
  final base = s.item(param1, percent: param2.toInt());
  final rate = (base.totalBytes - base.bytesDone) ~/ (param3.toInt() * 60);
  s.titleOnScreen = param1;
  s.afterOpen.add(
    (tester) => s.stream(tester, base, seconds: 20, bytesPerSecond: rate + 1),
  );
}
