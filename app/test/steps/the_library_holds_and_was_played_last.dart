import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';

/// Usage: the library holds {'Sci-fi/, Anna, Dune, Emma'} and {'Dune'} was played last
///
/// In this manual order; a name that ends in a slash is a folder.
Future<void> theLibraryHoldsAndWasPlayedLast(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await seedShelf(param1, param2);
}
