import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the reader shows chapter {10} and the {'Estimated position'} indicator is shown as off
Future<void> theReaderShowsChapterAndTheIndicatorIsShownAsOff(
  WidgetTester tester,
  num param1,
  String param2,
) async {
  final f = followScenario;
  expect(f.controller.location!.chapterIndex, param1.toInt() - 1);
  expect(f.title(tester), 'Title ${param1.toInt() - 1}');
  expect(followIndicatorText(tester), startsWith(param2));
  expect(followIndicatorText(tester), endsWith(', off'));
}
