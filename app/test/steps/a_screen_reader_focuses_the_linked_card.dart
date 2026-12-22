import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

import '../support/companion_card_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader focuses the linked card
///
/// The screen reader is on already; the scenario has no "opens" step, so
/// this opens the screen, then focuses the card's one-sentence summary.
Future<void> aScreenReaderFocusesTheLinkedCard(WidgetTester tester) async {
  ensureScreenReader(tester);
  await openCardBook(tester);
  await tester.pump();
  await tester.ensureVisible(find.byKey(companionCardKey));
  await tester.pump();
  final summary = find.descendant(
    of: find.byKey(companionCardKey),
    matching: find.bySemanticsLabel(RegExp(r'.+, .+, .+ MB')),
  );
  cardScenario.focused = tester.getSemantics(summary);
}
