import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';

import '../support/book_detail_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: the confirmation closes and {'Nothing was spent'} is shown and announced once
///
/// Nothing was sent to the plugin.
Future<void> theConfirmationClosesAndIsShownAndAnnouncedOnce(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(spendSheetKey), findsNothing);
  expect(find.text(param1), findsOneWidget);
  expect(searchA11y.said.where((s) => s == (param1, true)), hasLength(1));
  expect(bookScenario.ports.acquire.calls, isEmpty);
}
