import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows an entry that needs {1.2} GB more
Future<void> theDownloadsTabShowsAnEntryThatNeedsGbMore(
  WidgetTester tester,
  num param1,
) async {
  final s = downloadsScenario;
  s.titleOnScreen = 'Dracula';
  s.controller.set([
    s.item(
      'Dracula',
      state: DownloadEntryState.needsAttention,
      reason: 'low-storage',
      errorCode: 'low-storage',
      shortfall: StorageShortfall(
        neededBytes: (param1 * 1000000000).round(),
        freeBytes: 1000000000,
      ),
    ),
  ]);
}
