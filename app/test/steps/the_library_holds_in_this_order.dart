import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';

/// Usage: the library holds {'Sci-fi/, Anna, Dune'} in this order
///
/// A name that ends in a slash is a folder.
Future<void> theLibraryHoldsInThisOrder(
  WidgetTester tester,
  String param1,
) async {
  await seedLevel(param1);
}
