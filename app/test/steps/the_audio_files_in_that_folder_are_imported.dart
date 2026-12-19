import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/watched_folder_harness.dart';

/// Usage: the audio files in that folder are imported
///
/// A file is imported at the second scan that sees it unchanged. The scan is
/// started in the test's zone and real time passes in between (like
/// `runImport`) because the import reads and copies real files.
Future<void> theAudioFilesInThatFolderAreImported(WidgetTester tester) async {
  final watcher = await runningWatcher(tester);
  final before = libraryBaseline?.length ?? 0;
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  unawaited(watcher.scanNow());
  while ((await currentLibraryIds(tester)).length <= before) {
    if (DateTime.now().isAfter(deadline)) fail('the file was not imported');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    unawaited(watcher.scanNow());
  }
  expect(await currentLibraryIds(tester), hasLength(before + 1));
}
