import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_results.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows a {'Show more'} control in the section of {'Mock Store'}
Future<void> theSearchTabShowsAControlInTheSectionOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  addSearchPlugin(param2);
  final id = sourceIdOf(param2);
  searchScenario.port.handlers[id] = (_) async =>
      pageOf(5, id, nextPage: 'page-2');
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
  expect(find.byKey(searchFooterActionKey(id)), findsOneWidget);
}
