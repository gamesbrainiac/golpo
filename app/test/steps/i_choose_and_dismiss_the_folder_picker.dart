import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_widgets.dart';

import '../support/import_harness.dart';

/// Usage: I choose {'Folder'} and dismiss the folder picker
Future<void> iChooseAndDismissTheFolderPicker(
  WidgetTester tester,
  String choice,
) async {
  expect(choice, 'Folder');
  await tester.tap(find.byKey(importChooseFolderKey));
  await tester.pumpAndSettle();
  final picker = importRig().picker;
  expect(picker.isFolderOpen, isTrue, reason: 'the folder picker is not open');
  picker.dismissFolder();
  await tester.pumpAndSettle();
}
