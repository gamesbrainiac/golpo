import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/downloads_harness.dart';

/// Usage: no {'Play'} action is shown
Future<void> noActionIsShown(WidgetTester tester, String param1) async {
  final s = downloadsScenario;
  final entry = s.controller.current.single.entry;
  expect(find.byKey(downloadRowKey(entry.id)), findsOneWidget);
  expect(find.byKey(downloadControlKey(entry.id, 'play')), findsNothing);
  expect(find.widgetWithText(TextButton, param1), findsNothing);
}
