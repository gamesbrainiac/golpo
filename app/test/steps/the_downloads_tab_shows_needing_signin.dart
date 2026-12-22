import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: the Downloads tab shows {'Dracula'} needing sign-in
///
/// A needs-attention entry of the plugin whose fix is the core's sign-in.
Future<void> theDownloadsTabShowsNeedingSignin(
  WidgetTester tester,
  String param1,
) async {
  final s = downloadsScenario;
  s.titleOnScreen = param1;
  s.controller.set([
    s.item(
      param1,
      state: DownloadEntryState.needsAttention,
      percent: 40,
      reason: 'auth-required',
      fix: DownloadManager.signInFix,
    ),
  ]);
}
