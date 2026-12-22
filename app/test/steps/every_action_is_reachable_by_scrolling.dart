import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

/// Usage: every action is reachable by scrolling
///
/// The primary action is on screen (in its place or pinned under the list)
/// and "Show all chapters" scrolls into view and takes a tap.
Future<void> everyActionIsReachableByScrolling(WidgetTester tester) async {
  expect(find.byKey(pluginBookPrimaryKey), findsOneWidget);
  await tester.scrollUntilVisible(
    find.byKey(pluginBookChaptersToggleKey),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.byKey(pluginBookChaptersToggleKey));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(find.byKey(pluginBookPrimaryKey), findsOneWidget);
}
