import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/downloads_harness.dart';

/// Usage: a screen reader focuses the controls of {'Dracula'}
Future<void> aScreenReaderFocusesTheControlsOf(
  WidgetTester tester,
  String param1,
) async {
  await screenReaderOnDownloads(tester);
  final s = downloadsScenario;
  final id = s.controller.current.firstWhere((i) => i.entry.title == param1).id;
  s.controlNodes = controlNodesOf(tester, id);
}
