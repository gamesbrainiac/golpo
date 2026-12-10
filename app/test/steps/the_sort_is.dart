import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/library_harness.dart';

/// Usage: the sort is {'title'}
///
/// Stores the choice in the test library's settings, as an earlier session
/// of the app would have.
Future<void> theSortIs(WidgetTester tester, String param1) async {
  final sort = LibrarySort.values.singleWhere((s) => s.name == param1);
  await LibrarySortPreference(DriftSettingsStore(testLibrary.db)).write(sort);
}
