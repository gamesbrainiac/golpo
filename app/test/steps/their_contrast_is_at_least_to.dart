import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';

import '../support/player_text_harness.dart';

/// Usage: their contrast is at least {4.5} to {1}
Future<void> theirContrastIsAtLeastTo(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  final styles = readerStylesNow(tester);
  expect(
    contrastRatio(styles.body.color!, styles.background) / param2,
    greaterThanOrEqualTo(param1),
  );
}
