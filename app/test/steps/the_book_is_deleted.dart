import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_book.dart';

import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the book {'Dune'} is deleted
///
/// Opens the Library tab if it is not open yet, then deletes the book
/// through the library's one delete path while the screen is showing.
Future<void> theBookIsDeleted(WidgetTester tester, String param1) async {
  await ensureLibraryWithFakeLauncher(tester);
  await appContainer(tester)
      .read(deleteBookProvider)(testLibrary.bookIds[param1]!);
  await tester.pumpAndSettle();
}
