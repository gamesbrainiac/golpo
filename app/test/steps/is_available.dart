import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/downloads_harness.dart';

/// Usage: {'Play'} is available
///
/// The row's action is there, a 44 point target, and reads "Play Dracula".
Future<void> isAvailable(WidgetTester tester, String param1) async {
  final s = downloadsScenario;
  final entry = s.controller.current.single.entry;
  final control = find.byKey(downloadControlKey(entry.id, 'play'));
  expect(control, findsOneWidget);
  expect(
    find.descendant(of: control, matching: find.text(param1)),
    findsOneWidget,
  );
  final size = tester.getSize(
    find.descendant(of: control, matching: find.byType(TextButton)),
  );
  expect(size.width, greaterThanOrEqualTo(44));
  expect(size.height, greaterThanOrEqualTo(44));
  expect(
    tester.getSemantics(control),
    matchesSemantics(
      label: '$param1 ${entry.title}',
      isButton: true,
      hasEnabledState: true,
      isEnabled: true,
      hasTapAction: true,
    ),
  );
}
