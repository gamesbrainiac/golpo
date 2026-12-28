import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is on and the text was left at a place the listener had scrolled to
Future<void> theSwitchIsOnAndTheTextWasLeftAtAPlaceTheListenerHadScrolledTo(
  WidgetTester tester,
) async {
  textLeftAt = const TextLocation(chapterIndex: 1, blockIndex: 2);
  addTearDown(() => textLeftAt = null);
}
