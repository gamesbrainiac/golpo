import 'package:flutter_test/flutter_test.dart';

/// Usage: the book screen offers {'Download'} again
Future<void> theBookScreenOffersAgain(
  WidgetTester tester,
  String param1,
) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(find.text(param1), findsOneWidget);
  expect(find.text('Preparing download'), findsNothing);
}
