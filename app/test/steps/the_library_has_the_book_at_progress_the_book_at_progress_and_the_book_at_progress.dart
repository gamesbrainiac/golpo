import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has the book {'Started'} at {40}% progress, the book {'Fresh'} at {0}% progress and the book {'Done'} at {100}% progress
///
/// A book at 100% is one marked finished, as the player does at the end.
Future<void>
theLibraryHasTheBookAtProgressTheBookAtProgressAndTheBookAtProgress(
  WidgetTester tester,
  String param1,
  num param2,
  String param3,
  num param4,
  String param5,
  num param6,
) async {
  for (final (title, percent) in [
    (param1, param2),
    (param3, param4),
    (param5, param6),
  ]) {
    await testLibrary.addBook(
      title,
      percent: percent.round(),
      finished: percent >= 100,
    );
  }
}
