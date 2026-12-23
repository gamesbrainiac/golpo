import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/device_fixtures.dart';
import '../support/player_text_harness.dart';
import '../support/player_text_layout_harness.dart';
import '../support/reader_harness.dart';

/// Usage: the Text tab is open
///
/// The reader alone over a two-chapter text; when an earlier step set up a
/// device (a large system text size), the full-screen player on Text over a
/// four-chapter text instead, so the layout around the reader is the one
/// under test.
Future<void> theTextTabIsOpen(WidgetTester tester) async {
  if (device.textScale != 1) {
    await openPlayerOnLongText(tester);
    await tapTab(tester, playerTabTextKey);
    await settleText(tester);
    return;
  }
  await openReader(tester, plainChapters(2, 12));
}
