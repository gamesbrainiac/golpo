import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';
import '../support/library_checks.dart';
import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the highlighted tile
///
/// Turns the semantics tree on and opens the app; the handle is released by
/// the step that checks the tile's size.
Future<void> aScreenReaderFocusesTheHighlightedTile(WidgetTester tester) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureLibraryWithFakeLauncher(tester);
  expect(highlightedTile, findsOneWidget);
}
