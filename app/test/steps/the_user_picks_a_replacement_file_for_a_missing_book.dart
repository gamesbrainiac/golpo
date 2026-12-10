import 'package:flutter_test/flutter_test.dart';

import '../support/relocate_harness.dart';

/// Usage: the user picks a replacement file for a missing book
///
/// Chooses "Find the file" in the row's actions and picks a copy of the
/// missing file in the (fake) system picker.
Future<void> theUserPicksAReplacementFileForAMissingBook(
  WidgetTester tester,
) async {
  await ensureMissingBookLibrary(tester);
  await chooseLocate(tester, missingBookTitle, [pickableFile('a.mp3')]);
}
