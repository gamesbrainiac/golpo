import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the Text tab is following in landscape
///
/// The reader in a landscape-sized slot, following the audio of text chapter
/// 2, which plays a few minutes in.
Future<void> theTextTabIsFollowingInLandscape(WidgetTester tester) async {
  final f = await openAutoScroll(tester, size: const Size(640, 360));
  await f.tick(tester, 3);
  expect(f.indicatorText(tester), 'Estimated position  On');
  f.marked = f.controller.location;
}
