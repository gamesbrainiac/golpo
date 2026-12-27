import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';

/// Usage: no control to close the keyboard is shown
Future<void> noControlToCloseTheKeyboardIsShown(WidgetTester tester) async {
  expect(find.byKey(searchDoneKey), findsNothing);
}
