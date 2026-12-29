import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';

/// Usage: the user moves it over the middle of the tile of {'Sci-fi'}
Future<void> theUserMovesItOverTheMiddleOfTheTileOf(
  WidgetTester tester,
  String param1,
) async {
  await moveFinger(tester, middleOf(tester, param1));
}
