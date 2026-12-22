import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_text_harness.dart';

/// Usage: the Text tab is selected
Future<void> theTextTabIsSelected(WidgetTester tester) async {
  expect(tabLabel(tester, playerTabTextKey), 'Text, selected');
  expect(readerShowing, isTrue);
}
