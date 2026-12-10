import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/restore_harness.dart';

/// Usage: the last played book was deleted
///
/// The only book ever played is deleted from the library before the app
/// starts again; another book exists but was never played.
Future<void> theLastPlayedBookWasDeleted(WidgetTester tester) async {
  final book = await seedLastPlayedBook();
  await testLibrary.addBook('Emma');
  await testLibrary.repository.delete(book.id);
  expect(await testLibrary.progress.lastPlayedBook(), isNull);
}
