import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';

/// Usage: the tiles are {'Dune, Sci-fi, Anna, Emma'} in this order
///
/// Every tile on screen in reading order, so a repeated one is found too.
Future<void> theTilesAreInThisOrder(WidgetTester tester, String param1) async {
  expect(shownTitles(tester), param1.split(', '));
}
