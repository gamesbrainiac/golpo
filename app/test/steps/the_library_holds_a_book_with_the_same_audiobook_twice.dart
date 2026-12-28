import 'package:flutter_test/flutter_test.dart';

import '../support/copies_harness.dart';

/// Usage: the library holds a book with the same audiobook twice
Future<void> theLibraryHoldsABookWithTheSameAudiobookTwice(
  WidgetTester tester,
) async {
  await seedBookTwice();
}
