import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user taps {'Sign in to search Mock Store'}
///
/// Taps the first control showing that text.
Future<void> theUserTaps(WidgetTester tester, String param1) async {
  final target = find.text(param1).first;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settleSearch(tester);
}
