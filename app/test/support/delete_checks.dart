import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'library_harness.dart';
import 'shell_harness.dart';
import 'test_file_system.dart';

/// Pumps the app with the fake player under the Library tab.
Future<void> pumpLibraryForDelete(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
);

/// Pumps the app for a delete scenario unless a step already did.
Future<void> ensureLibraryForDelete(WidgetTester tester) async {
  if (!golpoAppPumped) await pumpLibraryForDelete(tester);
}

/// Puts the audio file and the cover of [book] on the test file system, where
/// the delete expects them.
void seedBookFiles(LibraryBook book) {
  testFileSystem.addFiles([
    '$testStorageRoot/Books/${book.id}/a.mp3',
    '$testStorageRoot/Covers/${book.id}.jpg',
  ]);
}

/// Whether any file of [book] is still on the test file system.
bool bookFilesRemain(LibraryBook book) => testFileSystem.files.any(
  (f) =>
      f.startsWith('$testStorageRoot/Books/${book.id}/') ||
      f == '$testStorageRoot/Covers/${book.id}.jpg',
);

/// Opens the actions menu of the row titled [title] and chooses Delete, which
/// opens the confirmation.
Future<void> chooseDelete(WidgetTester tester, String title) async {
  await tester.tap(find.byTooltip('Actions for $title'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(rowDeleteKey));
  await tester.pumpAndSettle();
}

/// Taps the confirmation's Delete action.
Future<void> confirmDelete(WidgetTester tester) async {
  await tester.tap(find.byKey(deleteConfirmKey));
  await tester.pumpAndSettle();
}

/// Taps the confirmation's Cancel action.
Future<void> cancelDelete(WidgetTester tester) async {
  await tester.tap(find.byKey(deleteCancelKey));
  await tester.pumpAndSettle();
}

/// The text of the open confirmation dialog (title and message).
String confirmationText(WidgetTester tester) {
  final dialog = find.byKey(deleteConfirmationKey);
  expect(dialog, findsOneWidget);
  return tester
      .widgetList<Text>(
        find.descendant(of: dialog, matching: find.byType(Text)),
      )
      .map((t) => t.data ?? '')
      .join('\n');
}
