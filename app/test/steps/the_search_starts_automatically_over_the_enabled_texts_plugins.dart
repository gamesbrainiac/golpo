import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_harness.dart';

/// Usage: the search starts automatically over the enabled texts plugins
Future<void> theSearchStartsAutomaticallyOverTheEnabledTextsPlugins(
  WidgetTester tester,
) async {
  final query = tester
      .widget<TextField>(find.byKey(linkTextFieldKey))
      .controller!
      .text;
  final calls = searchScenario.textPort.calls;
  expect(calls, isNotEmpty);
  expect(calls.map((c) => c.query).toSet(), {query});
}
