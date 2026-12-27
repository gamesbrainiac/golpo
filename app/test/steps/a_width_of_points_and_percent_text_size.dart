import 'package:flutter_test/flutter_test.dart';

import '../support/listening_large_text.dart';

/// Usage: a width of {320} points and {200} percent text size
Future<void> aWidthOfPointsAndPercentTextSize(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  startLargeTextCheck(param1, param2);
}
