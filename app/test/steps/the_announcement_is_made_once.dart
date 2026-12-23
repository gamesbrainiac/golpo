import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/preparing_world.dart';
import '../support/search_a11y_harness.dart';

/// Usage: the announcement is made once
///
/// Two more polls pass on the scenario clock; the same state is not said
/// again. Turns the screen reader off.
Future<void> theAnnouncementIsMadeOnce(WidgetTester tester) async {
  await passTime(tester, const Duration(seconds: 70));
  final said = searchA11y.said.where((s) => s.$1 == 'Preparing download');
  expect(said, hasLength(1), reason: 'said: ${searchA11y.said}');
  expect(preparingWorld.descriptors.calls, greaterThan(2));
  releaseScreenReader();
}
