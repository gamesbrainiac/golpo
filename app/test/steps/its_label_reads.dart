import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';

import '../support/player_ui_harness.dart';
import '../support/search_harness.dart';

/// Usage: its label reads {'Mock Store, problem'}
///
/// The spoken label of the chip the scenario last spoke of.
Future<void> itsLabelReads(WidgetTester tester, String param1) async {
  final name = searchScenario.chipName;
  if (name == null) throw UnimplementedError('its label reads "$param1"');
  ensureScreenReader(tester);
  await tester.pump();
  expect(
    tester.getSemantics(find.byKey(searchChipKey(chipSourceId(name)))).label,
    param1,
  );
  releaseScreenReader();
}
