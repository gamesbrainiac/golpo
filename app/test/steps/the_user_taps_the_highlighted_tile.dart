import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';
import '../support/library_checks.dart';

/// Usage: the user taps the highlighted tile
Future<void> theUserTapsTheHighlightedTile(WidgetTester tester) async {
  await ensureLibraryWithFakeLauncher(tester);
  await tester.tap(highlightedTile);
  await tester.pumpAndSettle();
}
