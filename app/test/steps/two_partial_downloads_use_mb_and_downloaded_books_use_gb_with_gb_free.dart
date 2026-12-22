import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: two partial downloads use {500} MB and downloaded books use {4} GB with {12} GB free
///
/// Two paused entries share the partial megabytes equally; the scenario's
/// finished bytes and free space are set on the fake controller.
Future<void> twoPartialDownloadsUseMbAndDownloadedBooksUseGbWithGbFree(
  WidgetTester tester,
  num param1,
  num param2,
  num param3,
) async {
  final s = downloadsScenario;
  final each = (param1 * 1000000 / 2).round();
  s.controller.set([
    s.item(
      'First partial book',
      state: DownloadEntryState.paused,
      bytesDone: each,
      totalMb: 1000,
    ),
    s.item(
      'Second partial book',
      state: DownloadEntryState.paused,
      bytesDone: each,
      totalMb: 1000,
    ),
  ]);
  s.controller.downloadedBytes = (param2 * 1000000000).round();
  s.controller.freeBytes = (param3 * 1000000000).round();
}
