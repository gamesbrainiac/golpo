import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} with less than {10} seconds of transfer measured
Future<void> theDownloadsTabShowsWithLessThanSecondsOfTransferMeasured(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final s = downloadsScenario;
  final base = s.item(param1, percent: 42);
  s.titleOnScreen = param1;
  s.afterOpen.add(
    (tester) => s.stream(
      tester,
      base,
      seconds: param2.toInt() - 1,
      bytesPerSecond: 241667,
    ),
  );
}
