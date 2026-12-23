import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: a live-region announcement states the failure
Future<void> aLiveregionAnnouncementStatesTheFailure(
  WidgetTester tester,
) async {
  expect(searchA11y.said, hasLength(1), reason: 'said once');
  final (message, polite) = searchA11y.said.single;
  expect(polite, isTrue);
  expect(message, startsWith('Could not link: '));
  expect(message.length, greaterThan('Could not link: '.length));
  releaseScreenReader();
}
