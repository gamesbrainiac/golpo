import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';
import '../support/library_checks.dart';

/// Usage: the user chooses to move {'Dune'} to a new folder {'Holiday'}
Future<void> theUserChoosesToMoveToANewFolder(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  listenToAnnouncements(tester);
  await ensureLibraryWithFakeLauncher(tester);
  await openMoveSheet(tester, param1);
  await nameNewFolder(tester, param2);
}
