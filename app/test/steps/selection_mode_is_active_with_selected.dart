import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_checks.dart';
import '../support/selection_checks.dart';

/// Usage: selection mode is active with {'Dune'} selected
///
/// As a Given it starts selection mode with a long press (the screen is
/// opened if no step did); as a Then it finds the mode already on.
Future<void> selectionModeIsActiveWithSelected(
  WidgetTester tester,
  String param1,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  if (!selectionModeShows) await longPressRow(tester, param1);
  expect(find.byKey(selectionBarKey), findsOneWidget);
  expect(tester.widget<Checkbox>(rowCheckbox(param1)).value, isTrue);
}
