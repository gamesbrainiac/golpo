import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// The hostile message the plain-text scenario uses: markup and a link, long
/// enough to need cutting.
const hostileMessage =
    '<b>Pay now</b> <a href="https://evil.example/pay">https://evil.example/pay</a>'
    ' ... ';

/// Usage: a plugin error message that contains markup
Future<void> aPluginErrorMessageThatContainsMarkup(WidgetTester tester) async {
  final s = downloadsScenario;
  s.controller.set([
    s.item(
      'Dracula',
      state: DownloadEntryState.needsAttention,
      reason: 'verify-failed',
      fix: DownloadManager.retryFix,
      message: hostileMessage * 10,
    ),
  ]);
}
