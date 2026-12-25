import 'package:flutter_test/flutter_test.dart';

import '../support/reader_a11y_harness.dart';

/// Usage: it is exposed as {'Illustration 2'}
///
/// The label starts with the words and says the position among the images.
Future<void> itIsExposedAs(WidgetTester tester, String param1) async {
  expect(readerA11y.focused, startsWith(param1));
}
