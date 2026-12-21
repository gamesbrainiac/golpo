import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

/// Usage: no balance is shown
Future<void> noBalanceIsShown(WidgetTester tester) async {
  expect(find.byKey(pluginBookBalanceKey), findsNothing);
  expect(find.textContaining('credits'), findsNothing);
}
