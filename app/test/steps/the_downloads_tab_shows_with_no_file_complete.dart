import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} with no file complete
Future<void> theDownloadsTabShowsWithNoFileComplete(
  WidgetTester tester,
  String param1,
) async {
  final s = downloadsScenario;
  s.titleOnScreen = param1;
  s.controller.set([s.item(param1, percent: 3)]);
}
