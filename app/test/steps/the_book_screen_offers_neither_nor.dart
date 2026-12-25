import 'package:flutter_test/flutter_test.dart';

/// Usage: the book screen offers neither {'Plugin settings'} nor {'Try again'}
Future<void> theBookScreenOffersNeitherNor(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(find.text(param1), findsNothing);
  expect(find.text(param2), findsNothing);
}
