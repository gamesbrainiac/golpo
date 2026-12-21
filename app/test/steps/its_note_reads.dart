import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_results.dart';

import '../support/search_harness.dart';

/// Usage: its note reads {'Mock Store, 20 results'}
///
/// "Its" is the header the previous step looked at: the note sits in the
/// header of the section named at the start of the note.
Future<void> itsNoteReads(WidgetTester tester, String param1) async {
  final name = param1.substring(0, param1.indexOf(', '));
  expect(
    find.descendant(
      of: find.byKey(searchSectionHeaderKey(sourceIdOf(name))),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
}
