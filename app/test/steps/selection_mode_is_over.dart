import 'package:flutter_test/flutter_test.dart';

import '../support/selection_checks.dart';

/// Usage: selection mode is over
Future<void> selectionModeIsOver(WidgetTester tester) async {
  expect(selectionModeShows, isFalse);
}
