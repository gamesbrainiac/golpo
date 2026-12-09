import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the library list lays out without clipping or overlap
Future<void> theLibraryListLaysOutWithoutClippingOrOverlap(
  WidgetTester tester,
) async {
  expectRowsLaidOutCleanly(tester);
}
