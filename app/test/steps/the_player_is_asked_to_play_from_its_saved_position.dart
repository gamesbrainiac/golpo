import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/library/testing.dart';

import '../support/library_harness.dart';

/// Usage: the player is asked to play {'Dune'} from its saved position
///
/// The launcher resumes a book from its saved position by contract; the
/// scenario checks that it was asked, once, for this book and for nothing
/// else.
Future<void> thePlayerIsAskedToPlayFromItsSavedPosition(
  WidgetTester tester,
  String param1,
) async {
  expect(testLauncher.calls, [
    (BookLauncherCallKind.resume, testLibrary.bookIds[param1]),
  ]);
}
