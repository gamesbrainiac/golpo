import 'package:flutter_test/flutter_test.dart';

import '../support/linked_relocate_harness.dart';

/// Usage: the library has the linked book {'Dune'} whose file is missing
Future<void> theLibraryHasTheLinkedBookWhoseFileIsMissing(
  WidgetTester tester,
  String param1,
) async {
  // The harness names its book "Dune", as the scenarios do.
  expect(param1, 'Dune');
  await ensureMissingLinkedBookLibrary(tester);
}
