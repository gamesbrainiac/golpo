import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart' show releaseScreenReader;
import '../support/reader_a11y_harness.dart';

/// Usage: each chapter and section heading is reachable as a heading
Future<void> eachChapterAndSectionHeadingIsReachableAsAHeading(
  WidgetTester tester,
) async {
  final found = readerA11y.headings;
  expect(found.map((h) => h.$1), contains('Chapter title 0'));
  expect(found, contains(('Heading one of 0', 1)));
  expect(found, contains(('Section two of 0', 2)));
  expect(
    found.map((h) => h.$1).toList().indexOf('Heading one of 0'),
    lessThan(found.map((h) => h.$1).toList().indexOf('Section two of 0')),
    reason: 'headings come in reading order',
  );
  releaseScreenReader();
}
