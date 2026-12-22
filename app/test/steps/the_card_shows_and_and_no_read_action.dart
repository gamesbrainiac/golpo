import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

/// Usage: the card shows {'Find a text'} and {'Add a file'} and no Read action
Future<void> theCardShowsAndAndNoReadAction(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final card = find.byKey(companionCardKey);
  expect(card, findsOneWidget);
  for (final label in [param1, param2]) {
    expect(
      find.descendant(of: card, matching: find.text(label)),
      findsOneWidget,
    );
  }
  expect(find.byKey(companionReadKey), findsNothing);
}
