import 'package:flutter_test/flutter_test.dart';

import '../support/shell_checks.dart';

/// Usage: no shell text is clipped or overlaps
Future<void> noShellTextIsClippedOrOverlaps(WidgetTester tester) async {
  expectNoClippedOrOverlappingText(tester);
}
