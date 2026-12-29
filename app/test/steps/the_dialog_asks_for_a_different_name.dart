import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/organize_text.dart';

/// Usage: the dialog asks for a different name
Future<void> theDialogAsksForADifferentName(WidgetTester tester) async {
  expect(find.text(newFolderTakenText), findsOneWidget);
}
