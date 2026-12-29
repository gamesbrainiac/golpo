import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/shell/golpo_navigation_rail.dart';
import 'package:golpo/widgets/adaptive_columns.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/landscape_harness.dart';
import '../support/library_checks.dart';

/// Usage: the list uses columns beside the navigation rail
Future<void> theListUsesColumnsBesideTheNavigationRail(
  WidgetTester tester,
) async {
  expect(railShows, isTrue, reason: 'the rail is shown in landscape');
  final list = find.byKey(libraryFolderListKey);
  final rail = tester.getRect(find.byType(GolpoNavigationRail));
  expect(tester.getRect(list).left, greaterThanOrEqualTo(rail.right - 0.5));
  final columns = {
    for (final e in anyLibraryRow.evaluate())
      tester.getTopLeft(find.byWidget(e.widget)).dx.round(),
  }.length;
  final size = tester.getSize(list);
  // As many as the tile width allows; a tile also leaves its title room.
  expect(
    columns,
    lessThanOrEqualTo(
      shelfColumnsFor(
        size.width - 2 * GolpoSpacing.screenPadding,
        viewportHeight: size.height,
      ),
    ),
  );
  expect(columns, greaterThan(1));
}
