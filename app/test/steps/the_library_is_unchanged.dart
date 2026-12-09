import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: the library is unchanged
///
/// The books and folders are the ones recorded when the app started running.
Future<void> theLibraryIsUnchanged(WidgetTester tester) async {
  expect(libraryBaseline, isNotNull, reason: 'the app was not started');
  expect(await currentLibraryIds(tester), libraryBaseline);
}
