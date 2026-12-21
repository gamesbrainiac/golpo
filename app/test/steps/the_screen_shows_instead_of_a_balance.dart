import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

/// Usage: the screen shows {'Sign in to Mock Store'} instead of a balance
Future<void> theScreenShowsInsteadOfABalance(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(find.byKey(pluginBookBalanceKey), findsNothing);
}
