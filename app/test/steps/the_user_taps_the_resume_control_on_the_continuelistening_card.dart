import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user taps the resume control on the continue-listening card
///
/// Seeds "Dune" saved at 25% (15:00 of its hour) and played last, unless a
/// step seeded it, starts the app with the real player and taps the card's
/// resume control.
Future<void> theUserTapsTheResumeControlOnTheContinuelisteningCard(
  WidgetTester tester,
) async {
  if (!testLibrary.bookIds.containsKey('Dune')) {
    await testLibrary.addBook('Dune', percent: 25);
    await testLibrary.markPlayed('Dune');
  }
  await ensureGolpoApp(tester);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(continueResumeKey));
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}
