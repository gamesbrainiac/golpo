import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_duplicate_dialog.dart';

/// Usage: the dialog content scrolls
Future<void> theDialogContentScrolls(WidgetTester tester) async {
  final scrollable = find.descendant(
    of: find.byKey(duplicateDialogKey),
    matching: find.byType(Scrollable),
  );
  expect(scrollable, findsOneWidget);
  final position = tester.state<ScrollableState>(scrollable).position;
  expect(position.maxScrollExtent, greaterThan(0));
  await tester.drag(scrollable, const Offset(0, -80));
  await tester.pumpAndSettle();
  expect(position.pixels, greaterThan(0));
  expect(tester.takeException(), isNull);
}
