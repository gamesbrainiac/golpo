import 'package:flutter/widgets.dart' show FocusManager;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';

import '../support/search_a11y_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Search tab is waiting for {'Mock Store'}
Future<void> theSearchTabIsWaitingFor(
  WidgetTester tester,
  String param1,
) async {
  recordAnnouncements(tester);
  addSearchPlugin(param1);
  searchScenario.hold(sourceIdOf(param1));
  await openSearchTab(tester);
  // The user is typing in the field: that is where focus is.
  await tester.tap(find.byKey(searchFieldKey));
  await typeQuery(tester, 'dracula');
  expect(find.text('Searching'), findsOneWidget);
  searchA11y.focusBefore = FocusManager.instance.primaryFocus;
  expect(searchA11y.focusBefore, isNotNull);
  searchA11y.said.clear();
}
