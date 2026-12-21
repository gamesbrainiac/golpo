import 'package:flutter_test/flutter_test.dart';

/// Usage: the narrator, chapters and description areas are not rendered
Future<void> theNarratorChaptersAndDescriptionAreasAreNotRendered(
  WidgetTester tester,
) async {
  expect(find.textContaining('Narrated'), findsNothing);
  expect(find.textContaining('Chapters'), findsNothing);
  expect(find.text('Description'), findsNothing);
}
