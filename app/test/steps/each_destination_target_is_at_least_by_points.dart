import 'package:flutter_test/flutter_test.dart';

import '../support/shell_checks.dart';

/// Usage: each destination target is at least {44} by {44} points
Future<void> eachDestinationTargetIsAtLeastByPoints(
  WidgetTester tester,
  num width,
  num height,
) async {
  expectTapTargets(tester, width, height);
}
