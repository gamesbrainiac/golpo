import 'package:flutter_test/flutter_test.dart';

import '../support/book_a11y_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader traverses the book detail screen
///
/// Walks the semantics tree in the order a screen reader visits it and keeps
/// what it read for the step that checks the order.
Future<void> aScreenReaderTraversesTheBookDetailScreen(
  WidgetTester tester,
) async {
  ensureScreenReader(tester);
  await tester.pumpAndSettle();
  bookTraversal = traversalText(tester);
}
