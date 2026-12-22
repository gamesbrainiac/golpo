import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

/// Usage: the card shows the title {'Dracula'}, {'Project Gutenberg'}, {'1.1 MB'}, {'24 of 24 audio chapters matched'} and Read, Change and Unlink
Future<void> theCardShowsTheTitleAndReadChangeAndUnlink(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
) async {
  final card = find.byKey(companionCardKey);
  expect(
    find.descendant(of: card, matching: find.text(param1)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: card, matching: find.text(param2)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: card, matching: find.textContaining(param3)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: card, matching: find.text(param4)),
    findsOneWidget,
  );
  for (final label in ['Read', 'Change', 'Unlink']) {
    expect(
      find.descendant(of: card, matching: find.text(label)),
      findsOneWidget,
    );
  }
}
