import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user taps a book row
///
/// Seeds "Dune" saved at 25% (15:00 of its hour) unless a step seeded it,
/// starts the app with the real player and taps the row.
Future<void> theUserTapsABookRow(WidgetTester tester) async {
  if (!testLibrary.bookIds.containsKey('Dune')) {
    await testLibrary.addBook('Dune', percent: 25);
  }
  await ensureGolpoApp(tester);
  await tester.tap(bookRowFinder('Dune'));
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}
