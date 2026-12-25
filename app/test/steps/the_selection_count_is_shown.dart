import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';

/// Usage: the selection count {1} is shown
Future<void> theSelectionCountIsShown(WidgetTester tester, num param1) async {
  expect(
    find.descendant(
      of: find.byKey(selectionBarKey),
      matching: find.text('${param1.round()} selected'),
    ),
    findsOneWidget,
  );
}
