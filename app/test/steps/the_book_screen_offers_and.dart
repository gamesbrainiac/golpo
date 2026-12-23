import 'package:flutter_test/flutter_test.dart';

/// Usage: the book screen offers {'Try again'} and {'Plugin settings'}
Future<void> theBookScreenOffersAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(find.text(param2), findsOneWidget);
}
