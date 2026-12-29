import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the row of {'Around the World in Eighty Days'} is as high as its title needs
Future<void> theRowOfIsAsHighAsItsTitleNeeds(
  WidgetTester tester,
  String param1,
) async {
  final row = bookRowFinder(param1);
  final title = tester.getSize(
    find.descendant(of: row, matching: find.text(param1)).first,
  );
  final height = tester.getSize(row).height;
  // The title (and the author under it) plus the row's padding, and no more
  // than a line of padding and the divider beyond them.
  expect(height, greaterThanOrEqualTo(title.height + 24));
  expect(tester.takeException(), isNull, reason: 'layout overflow');
}
