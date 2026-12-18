import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/library_checks.dart';
import '../support/library_harness.dart';

/// Usage: the library is browsing the folder {'Sci-fi'} sorted by {'author'}
///
/// Stores the sort, gives the folder two books whose author order differs
/// from their title order, and opens the folder.
Future<void> theLibraryIsBrowsingTheFolderSortedBy(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final sort = LibrarySort.values.singleWhere((s) => s.name == param2);
  await LibrarySortPreference(DriftSettingsStore(testLibrary.db)).write(sort);
  final folder = await testLibrary.addFolder(param1);
  await testLibrary.addBook(
    'Dune',
    author: 'Frank Herbert',
    parentId: folder.id,
  );
  await testLibrary.addBook(
    'Contact',
    author: 'Zed Sagan',
    parentId: folder.id,
  );
  await ensureLibraryWithFakeLauncher(tester);
  await tester.tap(folderRowFinder(param1));
  await tester.pumpAndSettle();
}
