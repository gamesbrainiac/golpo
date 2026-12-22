import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';

/// Usage: all {24} audio chapters are matched confidently
Future<void> allAudioChaptersAreMatchedConfidently(
  WidgetTester tester,
  num count,
) async {
  await startReviewScenario(tester, reviewPort(audio: count.toInt()));
}
