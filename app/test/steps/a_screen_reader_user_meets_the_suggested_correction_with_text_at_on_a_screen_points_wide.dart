import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_shift_port.dart';
import '../support/match_review_scenario.dart';

/// Usage: a screen reader user meets the suggested correction with text at 200% on a screen 320 points wide
Future<void>
aScreenReaderUserMeetsTheSuggestedCorrectionWithTextAtOnAScreenPointsWide(
  WidgetTester tester,
  num percent,
  num width,
) async {
  final shift = shiftedBook();
  await startReviewScenario(
    tester,
    shift.review,
    shift: shift,
    textScale: percent / 100,
    size: Size(width.toDouble(), 900),
  );
}
