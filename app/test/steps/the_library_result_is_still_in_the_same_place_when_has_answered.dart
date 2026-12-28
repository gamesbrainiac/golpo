import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/search_harness.dart';

/// Usage: the library result {'Dracula'} is still in the same place when {'Mock Store'} has answered
Future<void> theLibraryResultIsStillInTheSamePlaceWhenHasAnswered(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final row = searchRowFinder(param1, sourceId: 'library');
  final before = tester.getRect(row);
  searchScenario.clock.advance(pluginQueryDelay);
  await settleSearch(tester);
  expect(
    find.byKey(searchSectionHeaderKey(sourceIdOf(param2))),
    findsOneWidget,
  );
  expect(find.byKey(searchWaitingLineKey), findsNothing);
  expect(tester.getRect(row), before);
}
