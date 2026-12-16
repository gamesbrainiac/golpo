import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:material_ui/material_ui.dart';

import '../support/candidate_harness.dart';

/// Usage: the user opens {'Review details'} for the book {'dracula'}
///
/// Opens the book's actions and chooses the entry of that name.
Future<void> theUserOpensForTheBook(
  WidgetTester tester,
  String entry,
  String title,
) {
  final Key key = switch (entry) {
    'Review details' => rowReviewKey,
    'Find details online' => rowFindKey,
    _ => throw ArgumentError('Unknown book action "$entry"'),
  };
  return openCandidateSheet(tester, title, key);
}
