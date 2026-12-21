import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

/// Usage: no account area is shown
Future<void> noAccountAreaIsShown(WidgetTester tester) async {
  expect(find.byKey(pluginBookAccountKey), findsNothing);
  expect(find.textContaining('Sign in to'), findsNothing);
}
