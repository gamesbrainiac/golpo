import 'package:flutter_test/flutter_test.dart';

import '../support/search_a11y_harness.dart';

/// Usage: a live-region announcement reads {'Text linked to Dracula'}
Future<void> aLiveregionAnnouncementReads(
  WidgetTester tester,
  String text,
) async {
  expect(searchA11y.said, contains((text, true)));
  expect(
    searchA11y.said.where((e) => e.$1 == text),
    hasLength(1),
    reason: 'said once',
  );
}
