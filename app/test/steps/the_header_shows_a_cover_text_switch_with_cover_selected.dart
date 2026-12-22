import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_text_harness.dart';

/// Usage: the header shows a Cover / Text switch with Cover selected
Future<void> theHeaderShowsACoverTextSwitchWithCoverSelected(
  WidgetTester tester,
) async {
  expect(tabSwitch, findsOneWidget);
  expect(tabLabel(tester, playerTabCoverKey), 'Cover, selected');
  expect(tabLabel(tester, playerTabTextKey), 'Text');
}
