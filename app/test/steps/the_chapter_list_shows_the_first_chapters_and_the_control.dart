import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

/// Usage: the chapter list shows the first {10} chapters and the control {'Show all chapters'}
Future<void> theChapterListShowsTheFirstChaptersAndTheControl(
  WidgetTester tester,
  num param1,
  String param2,
) async {
  await tester.scrollUntilVisible(find.byKey(pluginBookChaptersToggleKey), 200);
  expect(find.text(param2), findsOneWidget);
  expect(find.text('Chapter ${param1.toInt()}'), findsOneWidget);
  expect(find.text('Chapter ${param1.toInt() + 1}'), findsNothing);
}
