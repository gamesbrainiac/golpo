import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';

import '../support/book_detail_harness.dart';

/// Usage: no sample control is shown
///
/// Neither the control nor its words, and the preview never opened a
/// backend, so the off-allowlist address was never fetched.
Future<void> noSampleControlIsShown(WidgetTester tester) async {
  expect(find.byKey(pluginSampleControlKey), findsNothing);
  expect(find.textContaining('sample'), findsNothing);
  expect(bookScenario.samples, isEmpty);
}
