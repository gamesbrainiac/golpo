import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} at {24} percent
Future<void> theDownloadsTabShowsAtPercent(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final s = downloadsScenario;
  s.titleOnScreen = param1;
  s.controller.set([s.item(param1, percent: param2.toInt())]);
}
