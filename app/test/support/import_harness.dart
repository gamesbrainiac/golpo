import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_lifecycle.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo/platform/incoming_files/fake_incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart' show FakeDocumentAccess;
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

  bool folderSupported;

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

  /// When set, the next file pick is a linked pick of these file names
  /// (nothing is staged or copied).
  List<String>? nextLinked;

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

  Completer<String?>? _openFolder;

  /// Answers the open folder picker with the directory at [path].
  void chooseFolder(String path) => _openFolder!.complete(path);

  /// Dismisses the open folder picker without choosing.
  void dismissFolder() => _openFolder!.complete(null);

  /// Whether a folder picker is open and waiting for an answer.
  bool get isFolderOpen => _openFolder != null && !_openFolder!.isCompleted;

  /// Makes the next file pick throw.
  Object? failWith;

  /// When set, a pick that chose something waits for this after the picker
  /// closed (the grant check of the real gateway); [onPicked] has been called
  /// by then.
  Completer<void>? holdGrants;

  /// Called when a grant check starts; the grants a pick "took".
  int pickedCalls = 0;

  @override
  Future<PickedFiles?> pickFiles({void Function()? onPicked}) async {
    filePickerOpened++;
    await holdFilePick?.future;
    final error = failWith;
    if (error != null) throw error;
    var wanted = nextFiles;
    nextFiles = null;
    if (holdOpen && wanted == null) {
      wanted = await (_open = Completer()).future;
    }
    final linked = nextLinked;
    nextLinked = null;
    if (linked != null || wanted != null) {
      pickedCalls++;
      onPicked?.call();
      await holdGrants?.future;
    }
    if (linked != null) {
      return PickedFiles.linked([
        for (final name in linked)
          LinkedSource(
            documentUri: 'content://docs/$name',
            displayName: name,
            grantUri: 'content://docs/$name',
            sizeBytes: 4 * 1024 * 1024,
          ),
      ]);
    }
    if (wanted == null) return null;
    final paths = <String>[];
    for (final (fixture, name) in wanted) {
      final dir = Directory(
        p.join(stagingDir.path, 'file_picker', 'pick-${staged.length}'),
      )..createSync(recursive: true);
      final target = File(p.join(dir.path, name));
      File(appFixturePath(fixture)).copySync(target.path);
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
  Future<String?> pickFolder({void Function()? onPicked}) async {
    folderPickerOpened++;
    var folder = nextFolder;
    nextFolder = null;
    if (holdOpen && folder == null) {
      folder = await (_openFolder = Completer<String?>()).future;
    }
    if (folder != null) {
      pickedCalls++;
      onPicked?.call();
      await holdGrants?.future;
    }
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

/// Path of an app-level fixture (`app/test/fixtures/`), or, when there is none
/// of that name, of the shared audio fixture of the core package.
String appFixturePath(String name) {
  final own = File(p.join(Directory.current.path, 'test', 'fixtures', name));
  return own.existsSync() ? own.path : fixturePath(name);
}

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

  /// The platform documents under the app: linked picks are granted here.
  final documents = FakeDocumentAccess();

  /// What other apps share with the app (the launching intent and shares
  /// into the running app).
  final incoming = FakeIncomingFiles();

  /// Makes the file [name] available as a document another app can share:
  /// the sender's temporary permission is not a persisted grant. Audio gets
  /// the fixture of its format, anything else some text. Returns the share.
  IncomingFile shareable(String name) {
    final uri = 'content://shared/$name';
    final extension = p.extension(name).replaceFirst('.', '');
    final format = AudioFormat.fromExtension(name);
    final bytes = format == null
        ? Uint8List.fromList('not audio'.codeUnits)
        : File(fixturePath('untagged.$extension')).readAsBytesSync();
    final mime = format == null ? 'application/pdf' : 'audio/$extension';
    documents
      ..addDocument(
        uri,
        displayName: name,
        sizeBytes: bytes.length,
        mimeType: mime,
        bytes: bytes,
      )
      ..grantTemporarily(uri);
    return IncomingFile(uri: uri, mimeType: mime);
  }

  /// Overrides to pass to `pumpGolpoApp`: the fake picker, the fake documents
  /// and a real storage directory under the importer.
  List<Override> get overrides => [
    filePickerGatewayProvider.overrideWithValue(picker),
    documentAccessProvider.overrideWithValue(documents),
    incomingFilesProvider.overrideWithValue(incoming),
  ];

  /// [overrides] plus an importer that hands imports to [scripted] when it is
  /// set and to the real pipeline otherwise (for the BDD steps, which decide
  /// after the app is running).
  List<Override> get overridesWithScript => [
    ...overrides,
    lifecycle.asOverride,
    libraryImporterProvider.overrideWith((ref) async {
      final real = CoreLibraryImporter(
        repository: await ref.watch(libraryRepositoryProvider.future),
        storageRoot: await ref.watch(storageRootProvider.future),
        duplicateResolver: ref.read(duplicateResolverProvider),
        documentAccess: documents,
      );
      final resolver = ref.read(duplicateResolverProvider);
      return SwitchableImporter(real, () => scripted?..bind(resolver));
    }),
  ];

  /// The lifecycle the app sees; the "app is left" and "app opens" steps
  /// drive it.
  final lifecycle = FakeLifecycleSource();

  /// When set, imports are driven by this importer (a BDD scenario that
  /// needs to control progress); otherwise the real pipeline runs.
  HeldImporter? scripted;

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

/// When the "Add books" chooser is showing, taps its Files choice, which
/// opens the file picker. Does nothing when the button opened the picker
/// itself.
Future<void> chooseFiles(WidgetTester tester) async {
  // The sheet slides in over a few frames.
  await tester.pump(const Duration(milliseconds: 500));
  final files = find.byKey(importChooseFilesKey);
  if (files.evaluate().isEmpty) return;
  await tester.tap(files);
  await tester.pumpAndSettle();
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

/// Sends each import to [scripted] when it returns one, else to [real].
class SwitchableImporter implements LibraryImporter {
  SwitchableImporter(this.real, this.scripted);

  final LibraryImporter real;
  final HeldImporter? Function() scripted;

  LibraryImporter get _target => scripted() ?? real;

  @override
  Future<ImportSummary> importFiles(
    List<String> paths, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) => _target.importFiles(
    paths,
    parentId: parentId,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

  @override
  Future<ImportSummary> importLinked(
    List<LinkedSource> sources, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) => _target.importLinked(
    sources,
    parentId: parentId,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

  @override
  Future<ImportSummary> importFolder(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) => _target.importFolder(
    path,
    parentId: parentId,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

  @override
  Future<void> cleanUpStaleImports() => real.cleanUpStaleImports();
}

/// An importer that reports progress and finishes when the test says so.
class HeldImporter implements LibraryImporter {
  final _done = Completer<ImportSummary>();
  void Function(ImportBatchProgress)? _onProgress;

  Override get asOverride => libraryImporterProvider.overrideWith((ref) async {
    bind(ref.read(duplicateResolverProvider));
    return this;
  });

  DuplicateResolver? _base;
  ApplyToAllResolver? _batchResolver;

  /// The app's duplicate resolver, which the pipeline would ask.
  void bind(DuplicateResolver resolver) => _base = resolver;

  /// The pipeline finds a duplicate: asks the app like the real pipeline does
  /// (through one apply-to-all wrapper per batch). Completes with the user's
  /// decision, or never when the batch is cancelled first.
  Future<DuplicateDecision> duplicate(DuplicateInfo info) =>
      (_batchResolver ??= ApplyToAllResolver(_base!)).resolve(info);

  /// How many duplicates the user was asked about in the current batch.
  int get asked => _batchResolver?.asked ?? 0;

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

  /// How many times an import was started, and the paths of the last one.
  int importCalls = 0;
  List<String> lastPaths = const [];

  /// The token of the running import.
  ImportCancelToken? token;

  /// Reports that [completed] of [total] files are done and file number
  /// [completed] (zero-based) is [inner] of the way through its [fileBytes].
  void advance({
    required int total,
    required int completed,
    required String name,
    double inner = 0,
    int fileBytes = 4 * 1024 * 1024,
    ImportStage stage = ImportStage.copying,
  }) => _onProgress?.call(
    ImportBatchProgress(
      requestIndex: completed,
      requestCount: total,
      completedBooks: completed,
      current: ImportProgress(
        stage: stage,
        fileIndex: completed,
        fileCount: total,
        fileName: name,
        fileBytesCopied: (fileBytes * inner).round(),
        fileBytesTotal: fileBytes,
        bytesCopied: (fileBytes * inner).round(),
        bytesTotal: fileBytes,
      ),
    ),
  );

  /// Finishes the import as the pipeline does after a cancel: the first
  /// [done] files imported, the rest not attempted.
  void finishCancelled(List<String> names, {required int done}) => finish(
    ImportSummary(
      imported: [
        for (final (i, n) in names.take(done).indexed)
          ImportedBookEntry(bookId: n, title: n, requestIndex: i),
      ],
      notAttempted: names.skip(done).toList(),
      cancelled: true,
    ),
  );

  @override
  Future<ImportSummary> importFiles(
    List<String> paths, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) {
    importCalls++;
    _batchResolver = null;
    lastPaths = paths;
    token = cancelToken;
    _onProgress = onProgress;
    return _done.future;
  }

  /// The sources of the last linked import.
  List<LinkedSource> lastLinked = const [];

  @override
  Future<ImportSummary> importLinked(
    List<LinkedSource> sources, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) {
    lastLinked = sources;
    return importFiles(
      [for (final s in sources) s.documentUri],
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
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

/// Whether the current BDD scenario says it runs on Android.
bool platformIsAndroid = false;

ImportTestRig? _bddRig;

/// The picker and storage the BDD steps share in the current scenario.
ImportTestRig importRig() {
  if (_bddRig == null) {
    // The BDD scenarios run as on Android, where "Add books" asks Files or
    // Folder; steps that pick files open the Files choice first.
    _bddRig = ImportTestRig(folderSupported: true);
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

/// An [AppLifecycleSource] the test drives.
class FakeLifecycleSource implements AppLifecycleSource {
  final _changes = StreamController<AppLifecycleState>.broadcast(sync: true);

  @override
  AppLifecycleState current = AppLifecycleState.resumed;

  @override
  Stream<AppLifecycleState> get changes => _changes.stream;

  /// Sends the app to [state] ("paused" is the background).
  void go(AppLifecycleState state) {
    current = state;
    _changes.add(state);
  }

  Override get asOverride => appLifecycleSourceProvider.overrideWithValue(this);
}

/// Collects what is announced to a screen reader while the test runs.
List<String> captureAnnouncements(WidgetTester tester) {
  final said = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final map = message as Map<Object?, Object?>;
      if (map['type'] == 'announce') {
        said.add((map['data']! as Map<Object?, Object?>)['message']! as String);
      }
      return null;
    },
  );
  addTearDown(
    () => messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      null,
    ),
  );
  return said;
}

/// The scripted batch of the current BDD scenario, if one is running.
class BddBatch {
  BddBatch(this.importer, this.names);

  final HeldImporter importer;
  final List<String> names;

  int get total => names.length;

  /// Reports that [completed] files are done and the next one has begun.
  void advanceTo(int completed, {ImportStage stage = ImportStage.copying}) =>
      importer.advance(
        total: total,
        completed: completed,
        name: names[completed],
        stage: stage,
      );
}

BddBatch? bddBatch;

/// What the current BDD scenario heard announced to a screen reader.
List<String>? bddAnnounced;

/// Set by a step that turned the semantics tree on only for the announcement
/// check: "the screen reader announces" releases the handle after looking.
bool releaseHandleAfterAnnounce = false;
