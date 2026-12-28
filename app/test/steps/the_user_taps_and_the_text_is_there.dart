import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';

import '../support/auto_scroll_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the user taps {'Estimated position'} and the text is there
Future<void> theUserTapsAndTheTextIsThere(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, 'Estimated position');
  await tester.tap(find.byKey(followIndicatorKey));
  for (var i = 0; i < 60 && markedText(tester) == null; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  final f = followScenario;
  expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
}
