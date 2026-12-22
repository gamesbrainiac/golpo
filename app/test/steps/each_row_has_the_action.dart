import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';

/// Usage: each row has the action {'Link to this book'}
Future<void> eachRowHasTheAction(WidgetTester tester, String param1) async {
  final rows = find.byType(ChooseBookRow);
  expect(rows, findsWidgets);
  for (final row in rows.evaluate()) {
    expect(
      find.descendant(
        of: find.byElementPredicate((e) => e == row),
        matching: find.text(param1),
      ),
      findsOneWidget,
    );
  }
}
