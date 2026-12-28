import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_results.dart';

/// Usage: no line about waiting plugins is shown
Future<void> noLineAboutWaitingPluginsIsShown(WidgetTester tester) async {
  expect(find.byKey(searchWaitingLineKey), findsNothing);
  expect(find.byKey(searchNowKey), findsNothing);
}
