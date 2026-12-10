import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

import '../support/player_ui_harness.dart';

/// Usage: every interactive control is at least {44} by {44} points
///
/// Every control of the player and its scrubber, measured by their boxes and
/// by their semantics nodes, which is what a switch or a finger can hit.
Future<void> everyInteractiveControlIsAtLeastByPoints(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  for (final key in [...playerTappableKeys, playerScrubberKey]) {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    final size = tester.getSize(find.byKey(key));
    expect(size.width, greaterThanOrEqualTo(param1), reason: '$key');
    expect(size.height, greaterThanOrEqualTo(param2), reason: '$key');
    final node = nodeOf(tester, key);
    expect(node.rect.width, greaterThanOrEqualTo(param1), reason: '$key node');
    expect(node.rect.height, greaterThanOrEqualTo(param2), reason: '$key node');
  }
  releaseScreenReader();
}
