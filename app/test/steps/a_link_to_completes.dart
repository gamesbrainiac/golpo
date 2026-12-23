import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

import '../features/companion_text/fake_card_port.dart';
import '../support/companion_card_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: a link to {'Dracula'} completes
///
/// The card under the book detail screen goes from preparing to linked.
Future<void> aLinkToCompletes(WidgetTester tester, String book) async {
  await _openCard(tester);
  cardScenario.port.emit(const CardConverting());
  await tester.pump();
  cardScenario.port.emit(const CardLinked(dracula));
  await _settle(tester);
}

Future<void> _openCard(WidgetTester tester) async {
  if (find.byKey(companionCardKey).evaluate().isNotEmpty) return;
  recordAnnouncements(tester);
  await openCardBook(tester);
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets a state change reach the screen.
Future<void> settleCardChange(WidgetTester tester) => _settle(tester);
