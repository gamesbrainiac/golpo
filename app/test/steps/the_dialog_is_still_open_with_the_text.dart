import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_note_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the dialog is still open with the text {'Notes'}
Future<void> theDialogIsStillOpenWithTheText(
  WidgetTester tester,
  String text,
) async {
  final field = tester.widget<TextField>(find.byKey(bookmarkNoteFieldKey));
  expect(field.controller!.text, text);
}
