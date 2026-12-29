import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the results can be scrolled
Future<void> theResultsCanBeScrolled(WidgetTester tester) async {
  final list = find.bySubtype<ListView>().first;
  final before = tester.getTopLeft(find.byType(SearchResultRow).first);
  await tester.drag(list, const Offset(0, -150));
  await tester.pumpAndSettle();
  final after = tester.getTopLeft(find.byType(SearchResultRow).first);
  expect(after.dy, lessThan(before.dy));
}
