import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

import 'library_harness.dart';

/// A [FilePickerGateway] whose answers the test chooses.
///
/// Files are "picked" by copying real audio fixtures into a staging directory
/// (like the plugin's cache), so tests can check the copies are deleted.
class FakeFilePicker implements FilePickerGateway {
  FakeFilePicker(this.stagingDir, {this.folderSupported = false});

  /// Where picked copies are staged.
  final Directory stagingDir;

  final bool folderSupported;

  @override
  bool get canPickFolder => folderSupported;

  /// How many times each picker was opened.
  int filePickerOpened = 0;
  int folderPickerOpened = 0;

  /// The staged copies handed out and whether each was released.
  final List<String> staged = [];
  int released = 0;

  /// What the next file pick returns: fixture name -> file name picked, or
  /// null for "cancelled".
  List<(String fixture, String name)>? nextFiles;

  /// What the next folder pick returns (a directory path), or null.
  String? nextFolder;

  /// Makes the next file pick wait for this to complete.
  Completer<void>? holdFilePick;

  /// When true a file pick stays open until [choose] or [dismiss] answers it
  /// (the BDD scenarios tap first and pick afterwards).
  bool holdOpen = false;
  Completer<List<(String fixture, String name)>?>? _open;

  /// Answers the open file picker with [files].
  void choose(List<(String fixture, String name)> files) =>
      _open!.complete(files);

  /// Dismisses the open file picker without choosing.
  void dismiss() => _open!.complete(null);

  /// Whether a file picker is open and waiting for an answer.
  bool get isOpen => _open != null && !_open!.isCompleted;

  /// Makes the next file pick throw.
  Object? failWith;

  @override
  Future<PickedFiles?> pickFiles() async {
    filePickerOpened++;
    await holdFilePick?.future;
    final error = failWith;
    if (error != null) throw error;
    var wanted = nextFiles;
    nextFiles = null;
    if (holdOpen && wanted == null) {
      wanted = await (_open = Completer()).future;
    }
    if (wanted == null) return null;
    final paths = <String>[];
    for (final (fixture, name) in wanted) {
      final dir = Directory(
        p.join(stagingDir.path, 'file_picker', 'pick-${staged.length}'),
      )..createSync(recursive: true);
      final target = File(p.join(dir.path, name));
      File(fixturePath(fixture)).copySync(target.path);
      paths.add(target.path);
      staged.add(target.path);
    }
    return PickedFiles(
      paths,
      onRelease: () async {
        released++;
        for (final path in paths) {
          final f = File(path);
          if (f.existsSync()) f.deleteSync();
        }
      },
    );
  }

  @override
  Future<String?> pickFolder() async {
    folderPickerOpened++;
    final folder = nextFolder;
    nextFolder = null;
    return folder;
  }
}

/// Path of a shared audio fixture of the core package.
String fixturePath(String name) => p.normalize(
  p.join(
    Directory.current.path,
    '..',
    'packages',
    'golpo_core',
    'test',
    'fixtures',
    'audio',
    name,
  ),
);

/// A temp directory removed when the test ends.
Directory tempDir(String prefix) {
  final dir = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

/// The fake picker and storage root of the current test.
class ImportTestRig {
  ImportTestRig({bool folderSupported = false})
    : storage = Directory(testStorageRoot),
      staging = tempDir('golpo-picker-') {
    picker = FakeFilePicker(staging, folderSupported: folderSupported);
  }

  final Directory storage;
  final Directory staging;
  late final FakeFilePicker picker;

  /// Overrides to pass to `pumpGolpoApp`: the fake picker and a real storage
  /// directory under the importer.
  List<Override> get overrides => [
    filePickerGatewayProvider.overrideWithValue(picker),
  ];

  /// Files left in the staging directory.
  List<String> get stagedLeft => [
    for (final e in staging.listSync(recursive: true))
      if (e is File) e.path,
  ];

  /// Files copied into `Books/` of the storage root.
  List<String> get storedFiles {
    final books = Directory(p.join(storage.path, 'Books'));
    if (!books.existsSync()) return [];
    return [
      for (final e in books.listSync(recursive: true))
        if (e is File && !p.basename(e.path).startsWith('.')) e.path,
    ];
  }
}

ProviderContainer appContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(GolpoApp)));

/// Runs [action] (typically a tap) in real time, then waits until the import
/// flow is idle again and lets the UI catch up. The import uses real files
/// and a copy isolate, which fake time cannot drive.
Future<void> runImport(
  WidgetTester tester,
  Future<void> Function() action,
) async {
  await action();
  final container = appContainer(tester);
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  // The flow starts after the chooser sheet has closed, which takes frames.
  final started = DateTime.now().add(const Duration(seconds: 2));
  var sawBusy = false;
  while (true) {
    final busy = container.read(importFlowProvider).busy;
    sawBusy = sawBusy || busy;
    if (!busy && (sawBusy || DateTime.now().isAfter(started))) break;
    if (DateTime.now().isAfter(deadline)) fail('the import did not finish');
    // Real time for the file and isolate work, then a frame for the UI.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  // Let the library stream deliver the new rows.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

/// An importer that reports progress and finishes when the test says so.
class HeldImporter implements LibraryImporter {
  final _done = Completer<ImportSummary>();
  void Function(ImportBatchProgress)? _onProgress;

  Override get asOverride =>
      libraryImporterProvider.overrideWith((ref) async => this);

  /// Reports [fraction] of the batch done.
  void progress(double fraction) => _onProgress?.call(
    ImportBatchProgress(
      requestIndex: 0,
      requestCount: 100,
      completedBooks: (fraction * 100).round(),
      current: null,
    ),
  );

  void finish(ImportSummary summary) => _done.complete(summary);

  @override
  Future<ImportSummary> importFiles(
    List<String> paths, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) {
    _onProgress = onProgress;
    return _done.future;
  }

  @override
  Future<ImportSummary> importFolder(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) => importFiles([path], onProgress: onProgress);

  /// How many times the startup cleanup ran.
  int cleanups = 0;

  @override
  Future<void> cleanUpStaleImports() async => cleanups++;
}

ImportTestRig? _bddRig;

/// The picker and storage the BDD steps share in the current scenario.
ImportTestRig importRig() {
  if (_bddRig == null) {
    _bddRig = ImportTestRig();
    addTearDown(() => _bddRig = null);
  }
  return _bddRig!;
}

/// The ids of the books and folders at the root of the test library the last
/// time the BDD "app is running" step looked.
List<String>? libraryBaseline;

/// The ids of the root items of the test library, in order.
Future<List<String>> currentLibraryIds(WidgetTester tester) async {
  final items = await tester.runAsync(
    () => testLibrary.repository.listChildren(null),
  );
  return [for (final item in items!) item.id];
}
