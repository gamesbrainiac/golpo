import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: I dismiss the file picker without choosing a file
Future<void> iDismissTheFilePickerWithoutChoosingAFile(
  WidgetTester tester,
) async {
  await chooseFiles(tester);
  final picker = importRig().picker;
  expect(picker.isOpen, isTrue, reason: 'the file picker is not open');
  picker.dismiss();
  await tester.pumpAndSettle();
}
