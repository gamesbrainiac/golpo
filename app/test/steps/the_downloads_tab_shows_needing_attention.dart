import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} needing attention
Future<void> theDownloadsTabShowsNeedingAttention(
  WidgetTester tester,
  String param1,
) async {
  final s = downloadsScenario;
  s.titleOnScreen = param1;
  s.controller.set([
    s.item(
      param1,
      state: DownloadEntryState.needsAttention,
      errorCode: 'verify-failed',
      fix: DownloadManager.retryFix,
    ),
  ]);
}
