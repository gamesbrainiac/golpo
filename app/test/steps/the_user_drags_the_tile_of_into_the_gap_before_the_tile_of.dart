import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';
import '../support/library_checks.dart';

/// Usage: the user drags the tile of {'Emma'} into the gap before the tile of {'Anna'}
///
/// By its handle, which is there in manual order.
Future<void> theUserDragsTheTileOfIntoTheGapBeforeTheTileOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  await dragByHandle(tester, param1, gapBefore(tester, param2));
}
