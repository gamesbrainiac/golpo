import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';

import '../support/player_ui_harness.dart';

/// Usage: a screen reader focuses the sample control
Future<void> aScreenReaderFocusesTheSampleControl(WidgetTester tester) async {
  final control = find.byKey(pluginSampleButtonKey);
  await tester.ensureVisible(control);
  await tester.pump();
  playerScenario.focusedNode = nodeOf(tester, pluginSampleButtonKey);
}
