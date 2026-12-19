import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/bookmark_text.dart';

/// Usage: an empty state explains how to add one
Future<void> anEmptyStateExplainsHowToAddOne(WidgetTester tester) async {
  expect(find.byKey(bookmarksEmptyKey), findsOneWidget);
  expect(find.text(bookmarksEmptyTitle), findsOneWidget);
  expect(find.text(bookmarksEmptyBody), findsOneWidget);
  expect(find.text(manualGroupTitle), findsNothing);
  expect(find.text(automaticGroupTitle), findsNothing);
}
