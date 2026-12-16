import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';

import '../support/library_harness.dart';

/// Usage: the save is refused
///
/// The edit screen stays open and the stored title is unchanged.
Future<void> theSaveIsRefused(WidgetTester tester) async {
  expect(find.byKey(editScreenKey), findsOneWidget);
  final id = testLibrary.bookIds['Dune']!;
  expect((await testLibrary.repository.getItem(id))?.title, 'Dune');
}
