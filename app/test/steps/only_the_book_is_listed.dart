import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';

import '../support/library_checks.dart';

/// Usage: only the book {'Fresh'} is listed
Future<void> onlyTheBookIsListed(WidgetTester tester, String param1) async {
  expect(bookRowFinder(param1), findsOneWidget);
  expect(find.byType(BookRow), findsOneWidget);
}
