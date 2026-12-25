import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';

/// Usage: the user chooses {'Mark finished'} for the selection
Future<void> theUserChoosesForTheSelection(
  WidgetTester tester,
  String param1,
) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(selectionBarKey),
      matching: find.text(param1),
    ),
  );
  await tester.pumpAndSettle();
}
