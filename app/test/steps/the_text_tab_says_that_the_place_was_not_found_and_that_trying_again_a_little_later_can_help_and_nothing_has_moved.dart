import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the Text tab says that the place was not found and that trying again a little later can help, and nothing has moved
Future<void>
theTextTabSaysThatThePlaceWasNotFoundAndThatTryingAgainALittleLaterCanHelpAndNothingHasMoved(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(
    tab.message(tester),
    'The place was not found. Trying again a little later can help.',
  );
  tab.expectNothingMoved(tester);
}
