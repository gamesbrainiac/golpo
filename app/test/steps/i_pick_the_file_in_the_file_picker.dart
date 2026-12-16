import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: I pick the file {'story.mp3'} in the file picker
///
/// The open picker answers with a real audio fixture of that name.
Future<void> iPickTheFileInTheFilePicker(
  WidgetTester tester,
  String fileName,
) async {
  await chooseFiles(tester);
  final picker = importRig().picker;
  expect(picker.isOpen, isTrue, reason: 'the file picker is not open');
  await runImport(
    tester,
    () async => picker.choose([('untagged.mp3', fileName)]),
  );
}
