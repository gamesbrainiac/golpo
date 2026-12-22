import 'package:flutter_test/flutter_test.dart';

import '../support/search_a11y_harness.dart';

/// Usage: the text scale is {200} percent
///
/// A 320 point wide phone at that scale; set before the screen is opened.
Future<void> theTextScaleIsPercent(WidgetTester tester, num param1) async {
  useNarrowPhone(tester, textScale: param1 / 100, height: 900);
}
