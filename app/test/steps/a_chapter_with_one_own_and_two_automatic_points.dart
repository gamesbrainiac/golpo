import 'package:flutter_test/flutter_test.dart';

import '../support/clear_corrections_harness.dart';

/// Usage: a chapter with one own and two automatic points
Future<void> aChapterWithOneOwnAndTwoAutomaticPoints(WidgetTester tester) =>
    openBothKindsScenario(tester);
