import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';

/// Usage: the user moves it over the gap before the tile of {'Anna'}
Future<void> theUserMovesItOverTheGapBeforeTheTileOf(
  WidgetTester tester,
  String param1,
) async {
  await moveFinger(tester, gapBefore(tester, param1));
}
