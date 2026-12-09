import 'package:flutter_test/flutter_test.dart';

/// Usage: the progress indicator shows {'2 of 5'}
///
/// The text is on screen (in the progress sheet, or in the strip).
Future<void> theProgressIndicatorShows(WidgetTester tester, String text) async {
  expect(find.textContaining(text), findsAtLeastNWidgets(1));
}
