import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_results.dart';

/// Usage: the line {'Plugins are searched when you stop typing'} is shown with {'Search now'}
Future<void> theLineIsShownWith(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.text(param1), findsOneWidget);
  final control = find.byKey(searchNowKey);
  expect(
    find.descendant(of: control, matching: find.text(param2)),
    findsOneWidget,
  );
  final size = tester.getSize(control);
  expect(size.width, greaterThanOrEqualTo(44));
  expect(size.height, greaterThanOrEqualTo(44));
  // No loading state for a source that was not asked.
  expect(find.text('Searching'), findsNothing);
}
