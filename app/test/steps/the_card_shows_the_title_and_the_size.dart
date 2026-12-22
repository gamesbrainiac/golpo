import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

/// Usage: the card shows the title {'Dracula'} and the size {'2 MB'}
Future<void> theCardShowsTheTitleAndTheSize(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final card = find.byKey(companionCardKey);
  expect(
    find.descendant(of: card, matching: find.text(param1)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: card, matching: find.textContaining(param2)),
    findsOneWidget,
  );
}
