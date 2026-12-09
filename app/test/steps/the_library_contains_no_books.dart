import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';

/// Usage: the library contains no books
///
/// The Library tab lists no rows until it has books, so its list is absent.
Future<void> theLibraryContainsNoBooks(WidgetTester tester) async {
  expect(find.byKey(libraryListKey), findsNothing);
}
