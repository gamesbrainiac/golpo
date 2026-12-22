import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: a partial entry of {500} MB
///
/// One paused entry whose partial file holds that many megabytes.
Future<void> aPartialEntryOfMb(WidgetTester tester, num param1) async {
  final s = downloadsScenario;
  s.controller.set([
    s.item(
      'Partial book',
      state: DownloadEntryState.paused,
      bytesDone: (param1 * 1000000).round(),
      totalMb: (param1 * 2).round(),
    ),
  ]);
}
