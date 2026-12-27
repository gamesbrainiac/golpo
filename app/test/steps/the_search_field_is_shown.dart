import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';

/// Usage: the search field is shown
Future<void> theSearchFieldIsShown(WidgetTester tester) async {
  expect(find.byKey(linkTextFieldKey), findsOneWidget);
}
