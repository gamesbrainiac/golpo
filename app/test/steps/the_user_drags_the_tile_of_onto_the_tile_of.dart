import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';
import '../support/library_checks.dart';

/// Usage: the user drags the tile of {'Ulysses'} onto the tile of {'Anna'}
Future<void> theUserDragsTheTileOfOntoTheTileOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  await dragTileOnto(tester, param1, param2);
}
