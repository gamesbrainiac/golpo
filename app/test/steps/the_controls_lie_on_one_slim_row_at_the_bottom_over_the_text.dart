import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/text_panel_checks.dart';

/// Usage: the controls lie on one slim row at the bottom over the text
///
/// Every control is on the row or one tap away in its menu; the text has the
/// middle of the whole window and goes on under the row to the lower edge.
Future<void> theControlsLieOnOneSlimRowAtTheBottomOverTheText(
  WidgetTester tester,
) async {
  expectOneSlimRow(tester);
  await expectControlsOnPanel(tester);
  final slot = tester.getRect(find.byKey(playerTextSlotKey));
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(slot.bottom, window.height);
  expect(slot.center.dx, closeTo(window.width / 2, 0.5));
  expect(slot.width, greaterThan(window.width / 2));
  expect(textBehindPanel(tester), isTrue);
}
