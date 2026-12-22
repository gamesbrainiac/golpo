import 'package:flutter_test/flutter_test.dart';

/// Usage: the footer shows {'500 MB in progress, 4 GB downloaded, 12 GB free'}
///
/// The footer is one text with that exact sentence.
Future<void> theFooterShows(WidgetTester tester, String param1) async {
  await tester.pumpAndSettle();
  expect(find.text(param1), findsOneWidget);
}
