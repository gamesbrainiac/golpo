import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';

/// Usage: the user chooses a new folder and names it {'Holiday'}
Future<void> theUserChoosesANewFolderAndNamesIt(
  WidgetTester tester,
  String param1,
) async {
  await nameNewFolder(tester, param1);
}
