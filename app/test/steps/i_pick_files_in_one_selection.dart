import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: I pick {3} {'m4b'} files in one selection
///
/// Up to three distinct fixtures are available per format; the files are
/// named `book-1.m4b` and so on.
Future<void> iPickFilesInOneSelection(
  WidgetTester tester,
  num count,
  String extension,
) async {
  const fixtures = ['tagged.m4b', 'cover-large.m4b', 'untagged.m4a'];
  expect(count, lessThanOrEqualTo(fixtures.length));
  await chooseFiles(tester);
  final picker = importRig().picker;
  expect(picker.isOpen, isTrue, reason: 'the file picker is not open');
  await runImport(
    tester,
    () async => picker.choose([
      for (var i = 0; i < count; i++) (fixtures[i], 'book-${i + 1}.$extension'),
    ]),
  );
}
