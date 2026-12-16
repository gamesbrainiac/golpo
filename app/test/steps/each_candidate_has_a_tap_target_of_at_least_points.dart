import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';

import '../support/candidate_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: each candidate has a tap target of at least {44} points
Future<void> eachCandidateHasATapTargetOfAtLeastPoints(
  WidgetTester tester,
  num points,
) async {
  for (final c in threeKeptCandidates('Open Library')) {
    final size = tester.getSize(find.byKey(candidateKey(c.key)));
    expect(size.height, greaterThanOrEqualTo(points));
    expect(size.width, greaterThanOrEqualTo(points));
  }
  expect(tester.takeException(), isNull);
  // The last step of the scenario that turned the screen reader on.
  releaseScreenReader();
}
