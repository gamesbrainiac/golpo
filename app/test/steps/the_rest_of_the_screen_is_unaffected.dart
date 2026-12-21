import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

/// Usage: the rest of the screen is unaffected
///
/// The header and the primary action are still there and enabled.
Future<void> theRestOfTheScreenIsUnaffected(WidgetTester tester) async {
  expect(find.text('Dracula'), findsWidgets);
  expect(find.text('Bram Stoker'), findsWidgets);
  expect(find.byKey(pluginBookPrimaryKey), findsOneWidget);
  expect(find.byKey(pluginBookRetryKey), findsNothing);
}
