import 'package:flutter_test/flutter_test.dart';

/// Usage: the choices {'Files'} and {'Folder'} are offered
///
/// Both choices are showing, once each.
Future<void> theChoicesAndAreOffered(
  WidgetTester tester,
  String first,
  String second,
) async {
  expect(find.text(first), findsOneWidget);
  expect(find.text(second), findsOneWidget);
}
