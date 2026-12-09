import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';

/// Usage: {3} books appear in the library
Future<void> booksAppearInTheLibrary(WidgetTester tester, num count) async {
  expect(find.byType(BookRow), findsNWidgets(count.toInt()));
}
