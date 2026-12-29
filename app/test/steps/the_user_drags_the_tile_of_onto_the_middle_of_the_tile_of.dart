import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';
import '../support/library_checks.dart';

/// Usage: the user drags the tile of {'Emma'} onto the middle of the tile of {'Anna'}
Future<void> theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  await dragOntoMiddle(tester, param1, param2);
}
