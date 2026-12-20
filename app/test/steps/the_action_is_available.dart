import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the action {'Move down'} is available
///
/// The item actions menu offers the entry. At the end of a list an order
/// action is listed but disabled; the screen reader action leaves it out.
/// Releases the screen reader handle the opening step took (the step may run
/// more than once; later calls find it released).
Future<void> theActionIsAvailable(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsOneWidget);
  screenReaderHandle?.dispose();
  screenReaderHandle = null;
}
