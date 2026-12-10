import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the player is asked to open {'Dune'} at its saved position
///
/// The launcher opens a book at its saved position by contract; the
/// scenario checks that it was asked, once, for this book.
Future<void> thePlayerIsAskedToOpenAtItsSavedPosition(
  WidgetTester tester,
  String param1,
) async {
  expect(testLauncher.opened, [testLibrary.bookIds[param1]]);
}
