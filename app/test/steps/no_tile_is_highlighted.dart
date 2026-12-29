import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';
import '../support/library_checks.dart';

/// Usage: no tile is highlighted
Future<void> noTileIsHighlighted(WidgetTester tester) async {
  expect(anyLibraryRow, findsWidgets);
  expect(highlightedTile, findsNothing);
}
