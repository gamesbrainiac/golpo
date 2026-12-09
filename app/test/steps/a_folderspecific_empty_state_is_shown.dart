import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_folder_screen.dart';

/// Usage: a folder-specific empty state is shown
Future<void> aFolderspecificEmptyStateIsShown(WidgetTester tester) async {
  expect(find.byKey(folderEmptyStateKey), findsOneWidget);
  expect(find.text('This folder is empty'), findsOneWidget);
}
