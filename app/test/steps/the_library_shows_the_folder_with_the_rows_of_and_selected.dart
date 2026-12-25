import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/library_list.dart';

import '../support/landscape_harness.dart';
import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the library shows the folder {'Sci-fi'} with the rows of {'Dune'} and {'Emma'} selected
///
/// The folder holds the two books and enough others to scroll; it is opened
/// on the current window and the two rows are selected (a long press, then a
/// tap) after the list was scrolled a little.
Future<void> theLibraryShowsTheFolderWithTheRowsOfAndSelected(
  WidgetTester tester,
  String folderName,
  String first,
  String second,
) async {
  final folder = await testLibrary.addFolder(folderName);
  await testLibrary.addBook(first, parentId: folder.id);
  await testLibrary.addBook(second, parentId: folder.id);
  await testLibrary.addBooks(40, parentId: folder.id);
  await pumpGolpoApp(
    tester,
    overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
  );
  await tester.tap(folderRowFinder(folderName));
  await tester.pumpAndSettle();
  await tester.longPress(bookRowFinder(first));
  await tester.pumpAndSettle();
  await tester.tap(bookRowFinder(second));
  await tester.pumpAndSettle();
  await tester.drag(find.byKey(libraryFolderListKey), const Offset(0, -150));
  await tester.pumpAndSettle();
  scrollBeforeRotation = visibleListScrollOffset(tester);
  expect(scrollBeforeRotation, greaterThan(0));
  addTearDown(() => scrollBeforeRotation = null);
}
