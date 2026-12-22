import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';

/// Usage: {20} of {24} audio chapters are matched and {3} matches are uncertain
Future<void> ofAudioChaptersAreMatchedAndMatchesAreUncertain(
  WidgetTester tester,
  num matched,
  num total,
  num uncertain,
) async {
  final port = reviewPort(
    audio: total.toInt(),
    uncertain: {for (var i = 0; i < uncertain; i++) i * 2},
    none: {for (var i = matched.toInt(); i < total; i++) i},
  );
  await startReviewScenario(tester, port);
}
