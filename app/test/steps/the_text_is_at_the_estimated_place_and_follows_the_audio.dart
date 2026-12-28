import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the text is at the estimated place and follows the audio
Future<void> theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(
  WidgetTester tester,
) async {
  listeningTab.expectBackAt(tester, 1, estimatedBlock);
}
