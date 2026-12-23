import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/acquisition_history_screen.dart';

import '../support/acquisition_clear_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the acquisition history lists only {'Emma'}
///
/// Opens the history screen after the restart; [param1] is the only title
/// listed and no other title is.
Future<void> theAcquisitionHistoryListsOnly(
  WidgetTester tester,
  String param1,
) async {
  // The restart before this step left an app with no overrides: reset the
  // tree so this app gets the store's overrides.
  await tester.pumpWidget(const SizedBox.shrink());
  await pumpGolpoApp(
    tester,
    location: acquisitionHistoryLocation,
    overrides: acquisitionHistoryOverrides(),
  );
  await tester.pumpAndSettle();
  expect(find.textContaining(param1), findsOneWidget);
  expect(find.textContaining('Dracula'), findsNothing);
}
