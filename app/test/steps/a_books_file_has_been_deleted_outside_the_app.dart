import 'package:flutter_test/flutter_test.dart';

import '../support/relocate_harness.dart';
import '../support/shell_harness.dart';

/// Usage: a book's file has been deleted outside the app
///
/// The library holds "Dune" at 40 percent whose audio file is gone from the
/// device, and a screen reader is on (the next steps read the row). The
/// library is on screen, so the background check has flagged the row.
Future<void> aBooksFileHasBeenDeletedOutsideTheApp(WidgetTester tester) async {
  screenReaderHandle = tester.ensureSemantics();
  await ensureMissingBookLibrary(tester);
}
