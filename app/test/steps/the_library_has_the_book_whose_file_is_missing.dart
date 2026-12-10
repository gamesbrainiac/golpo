import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/player_harness.dart';

/// Usage: the library has the book {'Dune'} whose file is missing
Future<void> theLibraryHasTheBookWhoseFileIsMissing(
  WidgetTester tester,
  String param1,
) async {
  await testLibrary.addBook(param1);
  // Every book of the harness has the one file `a.mp3`.
  testPlayer.missingFiles.add('a.mp3');
}
