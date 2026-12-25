import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/selection_checks.dart';

/// Usage: the user long-presses the row of {'Dune'}
Future<void> theUserLongpressesTheRowOf(
  WidgetTester tester,
  String param1,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  await longPressRow(tester, param1);
}
