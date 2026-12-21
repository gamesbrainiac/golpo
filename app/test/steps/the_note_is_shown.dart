import 'package:flutter_test/flutter_test.dart';

/// Usage: the note {'Add a plugin to search catalogues'} is shown
Future<void> theNoteIsShown(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsOneWidget);
}
