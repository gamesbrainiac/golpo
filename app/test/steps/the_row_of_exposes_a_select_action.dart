import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/selection_checks.dart';

/// Usage: the row of {'Dune'} exposes a select action
///
/// The row can be tapped by a screen reader (which toggles it) and carries a
/// custom Select or Deselect action.
Future<void> theRowOfExposesASelectAction(
  WidgetTester tester,
  String param1,
) async {
  final data = tester.getSemantics(bookRowFinder(param1)).getSemanticsData();
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  expect(
    rowCustomActions(tester, param1).intersection({'Select', 'Deselect'}),
    isNotEmpty,
  );
}
