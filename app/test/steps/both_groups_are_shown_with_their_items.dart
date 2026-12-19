import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/bookmark_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/bookmark_harness.dart';

/// Usage: both groups are shown with their items
///
/// The user's two bookmarks sit under their heading, the three automatic ones
/// under theirs, each group by position.
Future<void> bothGroupsAreShownWithTheirItems(WidgetTester tester) async {
  expect(find.text(manualGroupTitle), findsOneWidget);
  expect(find.text(automaticGroupTitle), findsOneWidget);
  final stored = await storedBookmarks(tester);
  final manual = stored.where((b) => b.isManual).toList();
  final automatic = stored.where((b) => !b.isManual).toList();
  expect(manual, hasLength(2));
  expect(automatic, hasLength(3));
  double top(Bookmark b) =>
      tester.getTopLeft(find.byKey(bookmarkRowKey(b.id))).dy;
  final order = [...manual, ...automatic];
  final tops = order.map(top).toList();
  expect(tops, orderedEquals([...tops]..sort()), reason: 'groups in order');
  expect(
    tester.getTopLeft(find.byKey(bookmarkManualHeaderKey)).dy,
    lessThan(top(manual.first)),
  );
  expect(
    tester.getTopLeft(find.byKey(bookmarkAutomaticHeaderKey)).dy,
    allOf(greaterThan(top(manual.last)), lessThan(top(automatic.first))),
  );
  expect(find.text('Great quote'), findsOneWidget);
  expect(find.text('Automatic bookmark'), findsNWidgets(3));
  expect(find.byType(EditableText), findsNothing);
}
