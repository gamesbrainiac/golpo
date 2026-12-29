import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';
import '../support/library_checks.dart';

/// Usage: the user holds the tile of {'Emma'} over the gap before the tile of {'Anna'}
Future<void> theUserHoldsTheTileOfOverTheGapBeforeTheTileOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  await liftTile(tester, param1);
  await moveFinger(tester, gapBefore(tester, param2));
}
