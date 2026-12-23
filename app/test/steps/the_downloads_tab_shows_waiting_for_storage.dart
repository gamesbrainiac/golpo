import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} waiting for storage
Future<void> theDownloadsTabShowsWaitingForStorage(
  WidgetTester tester,
  String param1,
) async {
  final s = downloadsScenario;
  s.titleOnScreen = param1;
  s.controller.set([
    s.item(
      param1,
      state: DownloadEntryState.waiting,
      reason: WaitingReason.storage.code,
      shortfall: const StorageShortfall(
        neededBytes: 2200000000,
        freeBytes: 1000000000,
      ),
    ),
  ]);
}
