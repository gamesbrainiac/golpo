import 'package:flutter_test/flutter_test.dart';

import '../support/search_a11y_harness.dart';

/// Usage: a polite announcement reads {'Mock Store, 20 results'}
Future<void> aPoliteAnnouncementReads(
  WidgetTester tester,
  String param1,
) async {
  final matches = searchA11y.said.where((s) => s.$1 == param1).toList();
  expect(matches, hasLength(1), reason: 'said: ${searchA11y.said}');
  expect(matches.single.$2, isTrue, reason: 'polite, not assertive');
}
