import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/organize_text.dart';

/// Usage: a message says that a folder {'Classics'} is there already
Future<void> aMessageSaysThatAFolderIsThereAlready(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(moveNameConflictText(param1)), findsOneWidget);
}
