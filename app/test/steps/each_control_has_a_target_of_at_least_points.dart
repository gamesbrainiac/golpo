import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: each control has a target of at least {44} points
Future<void> eachControlHasATargetOfAtLeastPoints(
  WidgetTester tester,
  num param1,
) async {
  for (final n in downloadsScenario.controlNodes) {
    expect(n.rect.width, greaterThanOrEqualTo(param1));
    expect(n.rect.height, greaterThanOrEqualTo(param1));
  }
  releaseScreenReader();
}
