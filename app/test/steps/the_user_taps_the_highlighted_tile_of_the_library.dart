import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';
import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user taps the highlighted tile of the library
///
/// Seeds "Dune" saved at 25% (15:00 of its hour) and played last, unless a
/// step seeded it, and starts the app with the real player.
Future<void> theUserTapsTheHighlightedTileOfTheLibrary(
  WidgetTester tester,
) async {
  if (!testLibrary.bookIds.containsKey('Dune')) {
    await testLibrary.addBook('Dune', percent: 25);
    await testLibrary.markPlayed('Dune');
  }
  await ensureGolpoApp(tester);
  await tester.pumpAndSettle();
  await tester.tap(highlightedTile);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}
