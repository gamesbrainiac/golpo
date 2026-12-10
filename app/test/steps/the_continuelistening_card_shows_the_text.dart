import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

/// Usage: the continue-listening card shows the text {'42%'}
Future<void> theContinuelisteningCardShowsTheText(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(
      of: find.byKey(continueCardKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
}
