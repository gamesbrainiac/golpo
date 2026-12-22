/// Step definitions for the `companion-texts` domain features. Every step
/// throws until the task named by its scenario's `@wip` tag (TXT-103 to
/// TXT-118) implements it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/backup_test_support.dart' show readZip;
import '../support/companion_backup_device.dart';
import '../support/companion_link_world.dart';
import '../support/delete_test_world.dart' show RecordingBookLauncher;
import '../support/drm_fixtures.dart';
import '../support/epub_hostile_corpus.dart';
import '../support/fake_text_converter.dart';
import '../support/import_test_file_systems.dart';
import '../support/text_download_world.dart';
import 'downloads_steps.dart' show expectNoDownloadStored, hasDownloadManager;
import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

const _megabyte = 1024 * 1024;

/// A TXT of [megabytes] MB with a line break every 80 bytes.
List<int> _txtOfMegabytes(int megabytes) {
  final bytes = List<int>.filled(megabytes * _megabyte, 0x61);
  for (var i = 79; i < bytes.length; i += 80) {
    bytes[i] = 0x0A;
  }
  return bytes;
}

/// The storage view of a book, read by "the user opens the storage view".
const _storageViewKey = 'companion.storageView';

/// Per-scenario state of the sniffing steps: the file system the file was
/// "picked" from and what the sniffer decided. The linking flow is a later
/// task (TXT-108), so these steps drive the sniffer directly.
final class _SniffWorld {
  final fs = MemoryImportFileSystem();
  var filesBefore = 0;
  TextSniffResult? result;
}

_SniffWorld _sniffWorld(ScenarioContext ctx) =>
    (ctx.state['companion.sniff'] ??= _SniffWorld()) as _SniffWorld;

Future<void> _sniffPath(ScenarioContext ctx, String path) async {
  final w = _sniffWorld(ctx);
  w.filesBefore = w.fs.filesUnder('/').length;
  w.result = await sniffTextFormat(w.fs, path);
}

/// What the TXT decoder made of a fixture. The linking flow is a later task
/// (TXT-108), so the TXT decoding steps drive the decoder directly.
TextDecodeResult? _decoded(ScenarioContext ctx) =>
    ctx.state['companion.decoded'] as TextDecodeResult?;

TextDecoded _decodedText(ScenarioContext ctx) {
  final result = _decoded(ctx);
  expect(result, isA<TextDecoded>(), reason: 'the text was refused: $result');
  return result! as TextDecoded;
}

TextSniffRefused _refused(ScenarioContext ctx) {
  final result = _sniffWorld(ctx).result;
  expect(result, isA<TextSniffRefused>(), reason: 'the file was accepted');
  return result! as TextSniffRefused;
}

/// Per-scenario state of the archive safety steps (TXT-104). The linking
/// flow is a later task (TXT-108), so these steps drive the EPUB archive
/// guard directly on a hostile archive built in the test, over a file
/// system that records every path it changes.
final class _GuardWorld {
  final fs = RecordingImportFileSystem(MemoryImportFileSystem());
  EpubArchiveResult? result;
}

const _guardStaging = '/storage/.golpo-text-staging/link';

_GuardWorld? _guardWorld(ScenarioContext ctx) =>
    ctx.state['companion.guard'] as _GuardWorld?;

Future<void> _guardArchive(ScenarioContext ctx, Uint8List bytes) async {
  final w = _GuardWorld();
  ctx.state['companion.guard'] = w;
  w.fs.inner.addFile('/picked/book.epub', bytes);
  w.result = await EpubArchiveGuard(
    fileSystem: w.fs,
    inflater: createIoZipInflater,
  ).extract(archivePath: '/picked/book.epub', stagingDirectory: _guardStaging);
}

EpubArchiveRefused _guardRefused(ScenarioContext ctx) {
  final result = _guardWorld(ctx)?.result;
  expect(result, isA<EpubArchiveRefused>(), reason: 'the EPUB was accepted');
  return result! as EpubArchiveRefused;
}

/// Per-scenario state of the DRM steps (TXT-106). The linking flow is a
/// later task (TXT-108), so these steps drive the DRM check directly: an
/// EPUB goes through the archive guard on a temporary directory first (the
/// in-memory file system keeps no written bytes), a MOBI is checked in
/// memory.
final class _DrmWorld {
  DrmCheckResult? result;
  List<String> stagedNames = const [];
}

_DrmWorld? _drmWorld(ScenarioContext ctx) =>
    ctx.state['companion.drm'] as _DrmWorld?;

DrmRejected _drmRejected(ScenarioContext ctx) {
  final result = _drmWorld(ctx)?.result;
  expect(result, isA<DrmRejected>(), reason: 'the book was accepted');
  return result! as DrmRejected;
}

Future<void> _drmEpub(ScenarioContext ctx, String encryptionXml) async {
  final w = _DrmWorld();
  ctx.state['companion.drm'] = w;
  final dir = Directory.systemTemp.createTempSync('golpo_drm_step');
  try {
    File('${dir.path}/book.epub')
        .writeAsBytesSync(epubWithEncryptionXml(encryptionXml));
    const fs = IoImportFileSystem();
    final staged =
        await const EpubArchiveGuard(
          fileSystem: fs,
          inflater: createIoZipInflater,
        ).extract(
          archivePath: '${dir.path}/book.epub',
          stagingDirectory: '${dir.path}/staging',
        );
    expect(staged, isA<EpubArchiveStaged>(), reason: 'guard refused: $staged');
    final files = (staged as EpubArchiveStaged).files;
    w.stagedNames = [for (final f in files) f.name];
    w.result = await checkStagedEpubDrm(fs, staged);
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Per-scenario state of the linking steps (TXT-108): the real service over a
/// temporary storage root, an in-memory library and the fake converter.
final class _LinkScenario {
  _LinkScenario(this.w);

  final CompanionLinkWorld w;
  final books = <String, String>{};

  /// What the last link or unlink ended with.
  CompanionLinkOutcome? outcome;

  /// The text linked to the book before the step under test.
  CompanionTextLink? before;

  /// The derived rows of the book before the step under test.
  BookDataCounts? dataBefore;

  /// The audiobook's rows before the first link or unlink.
  List<Object?>? facts;

  /// Bytes stored under `Texts/` before the step under test.
  int? bytesBefore;

  /// Ingests that had reached the worker before the step under test.
  int? preparesBefore;

  /// An unlinked text a Given put on the device.
  String? unlinkedTextId;

  /// A link or unlink was done in this scenario.
  var acted = false;

  /// The library over the scenario's database and its delete flow.
  late final DriftLibraryRepository repository = DriftLibraryRepository(w.db);
  late final LibraryDeleter deleter = LibraryDeleter(
    repository: repository,
    resolver: StorageResolver(FixedStorageRoot(w.storage)),
    fileSystem: const IoImportFileSystem(),
    launcher: RecordingBookLauncher([]),
  );

  /// Gets or makes the book [title]; makes it with the given facts.
  Future<String> book(
    String title, {
    String? author,
    String? coverPath,
    int chapters = 0,
  }) async => books[title] ??= await w.addBook(
    title,
    author: author,
    coverPath: coverPath,
    chapters: chapters,
  );

  /// Takes the audiobook's rows once, before the first change.
  Future<void> act(String bookId) async {
    facts ??= await w.audiobookFacts(bookId);
    acted = true;
  }
}

_LinkScenario _link(ScenarioContext ctx) {
  final existing = ctx.state['companion.link'] as _LinkScenario?;
  if (existing != null) return existing;
  final scenario = _LinkScenario(CompanionLinkWorld.create());
  addTearDown(scenario.w.dispose);
  return ctx.state['companion.link'] = scenario;
}

/// Per-scenario state of the text download steps (TXT-118): the offered file
/// and the download world over the scenario's link world.
final class _TextDownload {
  _TextDownload(this.ctx, this.w);

  final ScenarioContext ctx;
  final TextDownloadWorld w;
  String plugin = 'Project Gutenberg';
  String item = 'g345';
  List<int> bytes = const [];
  String? sha;
  final _mirrored = <String>{};

  /// Enqueues the offered text for the book [title] (once).
  Future<void> enqueueFor(String title) async {
    final s = _link(ctx);
    final id = await s.book(title);
    if (_mirrored.add(id)) await w.mirrorBook(id, title);
    if (w.rig.entryIds.containsKey(textTitle)) return;
    final outcome = await w.enqueue(
      id,
      w.descriptor(bytes, sha: sha, slug: item),
      itemId: item,
      pluginId: plugin,
    );
    expect(outcome, isA<EnqueueAccepted>(), reason: '$outcome');
  }

  /// The transfer finishes (twice for a wrong checksum: the first mismatch
  /// discards the file and downloads it again), and a link is recorded as
  /// the scenario's outcome.
  Future<void> finish() async {
    await w.serve(bytes);
    if (sha != null) await w.serve(bytes);
    final s = _link(ctx);
    for (final id in s.books.values) {
      final link = await s.w.service.linkOf(id);
      if (link != null) s.outcome = CompanionLinked(link: link);
    }
  }
}

Future<_TextDownload> _download(ScenarioContext ctx) async {
  final existing = ctx.state['companion.text-download'] as _TextDownload?;
  if (existing != null) return existing;
  final world = await TextDownloadWorld.create(linkWorld: _link(ctx).w);
  ctx.state[textDownloadWorldKey] = world;
  return ctx.state['companion.text-download'] = _TextDownload(ctx, world);
}

_LinkScenario? _linkIfAny(ScenarioContext ctx) =>
    ctx.state['companion.link'] as _LinkScenario?;

/// The refusal the last link ended with.
TextIngestRefused _linkRefused(_LinkScenario s) {
  final outcome = s.outcome;
  expect(outcome, isA<CompanionLinkNotStored>(), reason: '$outcome');
  final ingest = (outcome! as CompanionLinkNotStored).ingest;
  expect(ingest, isA<TextIngestRefused>(), reason: '$ingest');
  return ingest as TextIngestRefused;
}

/// Links [bytes] picked as [name] to the book [title]; a confirmed
/// replacement when [replace]. The state before is kept for the Then steps.
Future<void> _linkFile(
  ScenarioContext ctx,
  String title,
  String name,
  List<int> bytes, {
  bool replace = false,
}) async {
  final s = _link(ctx);
  final bookId = await s.book(title);
  await s.act(bookId);
  s.before = await s.w.service.linkOf(bookId);
  s.dataBefore = await s.w.bookData(bookId);
  final source = await s.w.pick(name, bytes);
  s.outcome = await s.w.service
      .link(source, bookId: bookId, replace: replace)
      .outcome;
}

/// A book linked to the sample EPUB, with matches when [withMatches].
Future<void> _givenLinked(
  ScenarioContext ctx,
  String title, {
  bool withMatches = false,
  List<int>? bytes,
  String name = 'sample-book.epub',
}) async {
  final s = _link(ctx);
  final bookId = await s.book(title, chapters: 2);
  final source = await s.w.pick(name, bytes ?? s.w.fixture('sample-book.epub'));
  final outcome = await s.w.service.link(source, bookId: bookId).outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  if (withMatches) await s.w.seedBookData(bookId);
  s.before = await s.w.service.linkOf(bookId);
  s.dataBefore = await s.w.bookData(bookId);
  s.bytesBefore = s.w.storedTextBytes();
}

Future<void> _unlink(
  ScenarioContext ctx,
  String title,
  UnlinkChoice choice,
) async {
  final s = _link(ctx);
  final bookId = await s.book(title);
  await s.act(bookId);
  s.before = await s.w.service.linkOf(bookId);
  await s.w.service.unlink(bookId, choice: choice);
}

/// Deletes the book [title] through the library delete flow.
Future<void> _deleteBook(
  ScenarioContext ctx,
  String title, {
  required bool alsoDeleteText,
}) async {
  final s = _link(ctx);
  final bookId = await s.book(title);
  final result = await s.deleter.delete(bookId, alsoDeleteText: alsoDeleteText);
  expect(result, isA<DeleteCompleted>(), reason: '$result');
}

CompanionLinked _linked(_LinkScenario s) {
  expect(s.outcome, isA<CompanionLinked>(), reason: '${s.outcome}');
  return s.outcome! as CompanionLinked;
}

/// Per-scenario state of the backup steps (TXT-111): a source device that
/// exports, and the device that restores.
final class _BackupScenario {
  final source = CompanionBackupDevice();
  CompanionBackupDevice? target;
  List<int>? backup;
  final installedPlugins = <String>{};
  final books = <String, String>{};
  CompanionBackupDevice? differentTarget;

  Future<void> close() async {
    await source.close();
    await target?.close();
    await differentTarget?.close();
  }
}

_BackupScenario _backup(ScenarioContext ctx) {
  final existing = ctx.state['companion.backup'] as _BackupScenario?;
  if (existing != null) return existing;
  final s = _BackupScenario();
  addTearDown(s.close);
  return ctx.state['companion.backup'] = s;
}

_BackupScenario? _backupIfAny(ScenarioContext ctx) =>
    ctx.state['companion.backup'] as _BackupScenario?;

Map<String, Object?> _sectionOf(_BackupScenario s) {
  final zip = readZip(Uint8List.fromList(s.backup!));
  return jsonDecode(zip['sections/companionTexts.json']!.text)
      as Map<String, Object?>;
}

Future<void> _linkedBackup(
  ScenarioContext ctx,
  String title, {
  required TextSourceKind kind,
  String? pluginId,
  String? itemId,
}) async {
  final s = _backup(ctx);
  final id = 'book-${title.toLowerCase()}';
  s.books[title] = id;
  await s.source.book(id);
  await s.source.link(id, kind: kind, pluginId: pluginId, pluginItemId: itemId);
  await s.source.seed(id);
  s.backup = await s.source.export();
}

/// Restores the backup into a fresh device (replace) and returns it.
Future<CompanionBackupDevice> _restoreInto(_BackupScenario s) async {
  final device = CompanionBackupDevice();
  await device.import(s.backup!, BackupImportMode.replace);
  return device;
}

/// Registers the steps of `features/companion-texts` tagged `@domain`.
void registerCompanionTextsSteps(StepRegistry registry) {
  registry
    ..define(
      'a backup of the book {string} linked to a text whose source was a local file',
      (ctx, args) =>
          _linkedBackup(ctx, args[0]! as String, kind: TextSourceKind.device),
    )
    ..define(
      'a backup of the book {string} linked to the text {string} of the plugin {string} with manual chapter corrections',
      (ctx, args) => _linkedBackup(
        ctx,
        args[0]! as String,
        kind: TextSourceKind.plugin,
        pluginId: args[2]! as String,
        itemId: args[1]! as String,
      ),
    )
    ..define('a file whose hash matches is accepted', (ctx, args) async {
      final s = _backup(ctx);
      final book = s.books.values.single;
      final restored = s.target ?? await _restoreInto(s);
      s.target = restored;
      final out = await restored.service.reattachFile(
        book,
        await restored.pick('same.epub', restored.fixture('sample-book.epub')),
      );
      expect(out, isA<CompanionReattached>(), reason: '$out');
      expect((out as CompanionReattached).hashMatched, isTrue);
    })
    ..define('a file with a different hash asks for confirmation', (
      ctx,
      args,
    ) async {
      final s = _backup(ctx);
      final book = s.books.values.single;
      // A second restore, so the file is missing again.
      final other = s.differentTarget = await _restoreInto(s);
      final out = await other.service.reattachFile(
        book,
        await other.pick(
          'other.txt',
          utf8.encode('A different plain text file.\n'),
        ),
      );
      expect(out, isA<CompanionReattachNeedsConfirmation>(), reason: '$out');
      expect(
        await other.service.isFileMissing((await other.service.linkOf(book))!),
        isTrue,
      );
    })
    ..define('a library with {int} linked texts', (ctx, args) async {
      final s = _backup(ctx);
      for (var i = 1; i <= (args[0]! as int); i++) {
        await s.source.book('book-$i');
        await s.source.link('book-$i');
      }
    })
    ..define('connectivity is lost during the transfer', (ctx, args) async {
      final d = await _download(ctx);
      d.w.rig.connectivity.kind = NetworkKind.offline;
      await d.w.rig.settle();
    })
    ..define('the downloaded file is discarded', (ctx, args) async {
      final w = (await _download(ctx)).w;
      final entry = await w.entry();
      expect(entry.state, DownloadEntryState.needsAttention);
      final dir = Directory(w.paths.entryDirectory(entry.id));
      expect(
        dir.existsSync()
            ? dir.listSync(recursive: true).whereType<File>()
            : <File>[],
        isEmpty,
        reason: 'no part or staged file is kept',
      );
    })
    ..define(
      'the enabled texts plugin {string} offers the EPUB {string} of {int} bytes',
      (ctx, args) async {
        (await _download(ctx))
          ..plugin = args[0]! as String
          ..item = args[1]! as String
          ..bytes = TextDownloadWorld.epubOfSize(args[2]! as int)
          ..sha = null;
      },
    )
    ..define(
      'the enabled texts plugin {string} offers the EPUB {string} with a wrong SHA-{int}',
      (ctx, args) async {
        (await _download(ctx))
          ..plugin = args[0]! as String
          ..item = args[1]! as String
          ..bytes = _link(ctx).w.fixture('sample-book.epub')
          ..sha = '0' * 64;
      },
    )
    ..define('the host downloads and validates the file', (ctx, args) async {
      final w = (await _download(ctx)).w;
      expect((await w.entry()).state, DownloadEntryState.finished);
    })
    ..define('the plugin {string} is removed during the transfer', (
      ctx,
      args,
    ) async {
      await (await _download(ctx)).w.removePlugin(args[0]! as String);
    })
    ..define('the text {string} of {string} is downloading for {string}', (
      ctx,
      args,
    ) async {
      final d = await _download(ctx);
      expect(d.item, args[0]);
      expect(d.plugin, args[1]);
      await d.enqueueFor(args[2]! as String);
    })
    ..define('the transfer is cancelled and the partial files are deleted', (
      ctx,
      args,
    ) async {
      final w = (await _download(ctx)).w;
      final id = w.rig.idOf(textTitle);
      expect(await w.rig.store.queue(), isEmpty);
      expect(w.rig.engine.cancelled, contains(w.rig.transferOf(textTitle, 0)));
      expect(Directory(w.paths.entryDirectory(id)).existsSync(), isFalse);
    })
    ..define(
      'the transfer resumes and the file is validated before {string} is linked',
      (ctx, args) async {
        final d = await _download(ctx);
        final book = await _link(ctx).book(args[0]! as String);
        expect(await _link(ctx).w.service.linkOf(book), isNull);
        expect(d.w.rig.engine.running, isNotEmpty, reason: 'it resumed');
        await d.finish();
        expect((await d.w.entry()).state, DownloadEntryState.finished);
        expect(await _link(ctx).w.service.linkOf(book), isNotNull);
      },
    )
    ..define('the user links the text {string} of {string} to {string}', (
      ctx,
      args,
    ) async {
      final d = await _download(ctx);
      expect(d.item, args[0]);
      expect(d.plugin, args[1]);
      await d.enqueueFor(args[2]! as String);
      await d.finish();
    })
    ..define(
      'each remaining result shows its {string} size when known',
      (ctx, args) =>
          _pending('each remaining result shows its {string} size when known'),
    )
    ..define(
      'it shows an audio line of {int} MB and a {string} line of {int} MB separately',
      (ctx, args) {
        final book = ctx.state[_storageViewKey] as BookStorage?;
        expect(book, isNotNull, reason: 'the storage view was not opened');
        // The "Companion text" line is the text's original plus its cache.
        expect(args[1], 'Companion text');
        expect(book!.ownedBytes, (args[0]! as int) * _megabyte);
        expect(
          book.companionTextBytes,
          greaterThanOrEqualTo((args[2]! as int) * _megabyte),
        );
        expect(
          book.companionTextBytes,
          lessThan(((args[2]! as int) + 1) * _megabyte),
          reason: 'the cache is a fraction of the original text',
        );
      },
    )
    ..define('linking is refused with the amount needed', (ctx, args) {
      final outcome = _link(ctx).outcome;
      expect(outcome, isA<CompanionLinkNotStored>(), reason: '$outcome');
      final ingest = (outcome! as CompanionLinkNotStored).ingest;
      expect(ingest, isA<TextIngestNoSpace>(), reason: '$ingest');
      final noSpace = ingest as TextIngestNoSpace;
      expect(noSpace.freeBytes, _link(ctx).w.freeSpace.bytes);
      expect(noSpace.missingBytes, greaterThan(0));
      expect(noSpace.message, contains('more space is needed'));
    })
    ..define('nothing is stored', (ctx, args) async {
      // Shared with the downloads "Descriptor limits" scenario.
      if (hasDownloadManager(ctx)) return expectNoDownloadStored(ctx);
      final link = _linkIfAny(ctx);
      if (link != null) {
        expect(await link.w.db.select(link.w.db.companionTexts).get(), isEmpty);
        expect(link.w.storedTextBytes(), 0);
        return;
      }
      final w = _sniffWorld(ctx);
      expect(
        w.result,
        isNotNull,
        reason: 'no file was linked in this scenario',
      );
      expect(w.fs.filesUnder('/').length, w.filesBefore);
      expect(w.fs.writeCalls, 0);
    })
    ..define('nothing is written outside the staging area', (ctx, args) async {
      final w = _guardWorld(ctx);
      expect(w?.result, isNotNull, reason: 'no EPUB was read in this scenario');
      for (final path in w!.fs.changedPaths) {
        expect(
          path == _guardStaging || path.startsWith('$_guardStaging/'),
          isTrue,
          reason: 'changed $path outside staging',
        );
      }
      if (w.result is EpubArchiveRefused) {
        expect(await w.fs.list(_guardStaging), isEmpty);
      }
    })
    ..define(
      'only results offering {string} remain',
      (ctx, args) => _pending('only results offering {string} remain'),
    )
    ..define(
      'parsing is refused for that file without expanding the entities',
      (ctx, args) async {
        final s = _link(ctx);
        final refused = _linkRefused(s);
        expect(refused.reason, TextRefusal.corrupt);
        expect(refused.detail, contains('declares a DOCTYPE or entities'));
        // The stand-in refused on the declaration alone; nothing was
        // expanded, converted or kept.
        expect(s.w.converter.requests, hasLength(1));
        expect(s.w.stagingEmpty, isTrue);
        expect(await s.w.allTextRows(), isEmpty);
      },
    )
    ..define('reading stops at the limit', (ctx, args) async {
      final refused = _guardRefused(ctx);
      expect(refused.reason, TextRefusal.archiveLimits);
      expect(
        refused.bytesWritten,
        lessThanOrEqualTo(CompanionTextLimits.maxArchiveExpansionBytes),
      );
      expect(await _guardWorld(ctx)!.fs.list(_guardStaging), isEmpty);
    })
    ..define(
      'the Link a text search for {string} is answered by both plugins',
      (ctx, args) => _pending(
        'the Link a text search for {string} is answered by both plugins',
      ),
    )
    ..define(
      'the Link a text search for {string} is answered with results in the formats {string} and {string}',
      (ctx, args) => _pending(
        'the Link a text search for {string} is answered with results in the formats {string} and {string}',
      ),
    )
    ..define('the backup contains no text file bytes', (ctx, args) {
      final zip = readZip(Uint8List.fromList(_backup(ctx).backup!));
      for (final name in zip.keys) {
        expect(name, isNot(contains('Texts/')));
        expect(name, isNot(matches(r'\.(epub|mobi|txt)$')));
      }
      // The text bytes (a zip) never appear: no entry holds the EPUB.
      final epub = _backup(ctx).source.fixture('sample-book.epub');
      for (final e in zip.values) {
        expect(e.bytes.length, lessThan(epub.length));
      }
    })
    ..define('the backup is restored', (ctx, args) async {
      final s = _backup(ctx);
      s.target = await _restoreInto(s);
    })
    ..define('the backup lists {int} links', (ctx, args) {
      final texts = (_sectionOf(_backup(ctx))['texts']! as List)
          .cast<Map<String, Object?>>();
      expect(texts.where((t) => t['book'] != null), hasLength(args[0]! as int));
    })
    ..define('the book {string} is deleted', (ctx, args) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      expect(await s.repository.getItem(bookId), isNull);
      expect(await s.w.bookData(bookId), (
        matches: 0,
        positions: 0,
        corrections: 0,
      ));
    })
    ..define(
      'the companion card state of {string} is {string} with the action {string}',
      (ctx, args) async {
        final s = _backup(ctx);
        final target = s.target!;
        final link = await target.service.linkOf(s.books[args[0]! as String]!);
        expect(link, isNotNull);
        final state = await target.service.isFileMissing(link!)
            ? 'Text file missing'
            : 'linked';
        expect(state, args[1]! as String);
        expect(MissingFileAction.forSource(link.sourceKind).label, args[2]);
        if (link.sourceKind == TextSourceKind.plugin) {
          expect(s.installedPlugins, contains(link.pluginId));
        }
      },
    )
    ..define(
      'the decoded text contains the curly quotes {string}',
      (ctx, args) =>
          expect(_decodedText(ctx).text, contains(args[0]! as String)),
    )
    ..define(
      'the decoded text contains {string}',
      (ctx, args) =>
          expect(_decodedText(ctx).text, contains(args[0]! as String)),
    )
    ..define(
      'the decoded text does not start with a byte-order mark',
      (ctx, args) =>
          expect(_decodedText(ctx).text.startsWith('\uFEFF'), isFalse),
    )
    ..define(
      'the enabled texts plugins {string} and {string} in that order',
      (ctx, args) => _pending(
        'the enabled texts plugins {string} and {string} in that order',
      ),
    )
    ..define('the free space is {int} MB', (ctx, args) {
      _link(ctx).w.freeSpace.bytes = (args[0]! as int) * _megabyte;
    })
    ..define(
      'the library holds the book {string} with {int} MB of audio and a linked text of {int} MB',
      (ctx, args) async {
        final s = _link(ctx);
        final title = args[0]! as String;
        final bookId = await s.book(title, chapters: 2);
        // The audio is only counted by its stored size: no file is written.
        await s.w.db
            .into(s.w.db.bookParts)
            .insert(
              BookPartsCompanion.insert(
                id: 'part-$bookId',
                bookId: bookId,
                partIndex: 0,
                relativePath: 'Books/$bookId/01.mp3',
                sizeBytes: Value((args[1]! as int) * _megabyte),
              ),
            );
        await _givenLinked(
          ctx,
          title,
          bytes: _txtOfMegabytes(args[2]! as int),
          name: 'big.txt',
        );
      },
    )
    ..define('the obfuscated fonts are ignored', (ctx, args) {
      final s = _link(ctx);
      _linked(s);
      // The converter was handed only what the archive guard staged, which
      // never includes fonts, so none is read or kept.
      final epub = s.w.converter.requests.single.epub;
      expect(epub, isNotNull);
      expect(
        epub!.files.where(
          (f) => obfuscatableFontExtensions.contains(
            f.name.split('.').last.toLowerCase(),
          ),
        ),
        isEmpty,
      );
    })
    ..define(
      'the plugin {string} is installed on a new device',
      (ctx, args) => _backup(ctx).installedPlugins.add(args[0]! as String),
    )
    ..define(
      'the results are in {int} sections named {string} and {string} in plugin management order',
      (ctx, args) => _pending(
        'the results are in {int} sections named {string} and {string} in plugin management order',
      ),
    )
    ..define(
      'the search state has the section {string} with results badged {string}',
      (ctx, args) => _pending(
        'the search state has the section {string} with results badged {string}',
      ),
    )
    ..define(
      'the section {string} comes after the section of {string}',
      (ctx, args) =>
          _pending('the section {string} comes after the section of {string}'),
    )
    ..define('the text file and the derived data are removed', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      expect(await s.w.allTextRows(), isEmpty);
      expect(await s.w.service.unlinkedTexts(), isEmpty);
      expect(s.w.textDirectories(), isEmpty);
    })
    ..define(
      'the text is rejected as unsafe',
      (ctx, args) =>
          expect(_guardRefused(ctx).message, TextRefusal.unsafe.message),
    )
    ..define(
      'the text is rejected with a message naming the formats {string}',
      (ctx, args) =>
          expect(_refused(ctx).message, contains(args[0]! as String)),
    )
    ..define('the text is rejected with {string}', (ctx, args) {
      final decoded = _decoded(ctx);
      final linking = _linkIfAny(ctx);
      expect(
        linking?.outcome != null
            ? _linkRefused(linking!).message
            : _drmWorld(ctx) != null
            ? _drmRejected(ctx).message
            : _guardWorld(ctx) != null
            ? _guardRefused(ctx).message
            : decoded is TextDecodeRefused
            ? decoded.message
            : _refused(ctx).message,
        args[0]! as String,
      );
    })
    ..define('the text is restored with the saved corrections', (
      ctx,
      args,
    ) async {
      final s = _backup(ctx);
      final book = s.books.values.single;
      final target = s.target!;
      final link = (await target.service.linkOf(book))!;
      expect(await target.service.isFileMissing(link), isFalse);
      expect(await target.data(book), (
        matches: 1,
        positions: 1,
        corrections: 1,
      ));
    })
    ..define('the user chooses {string}', (ctx, args) async {
      final choice = args[0]! as String;
      final s = _backupIfAny(ctx);
      if (s == null || s.target == null) _pending('the user chooses $choice');
      final target = s.target!;
      final book = s.books.values.single;
      final link = (await target.service.linkOf(book))!;
      expect(choice, MissingFileAction.forSource(link.sourceKind).label);
      // "Download again" fetches the plugin's file again; the fixture
      // stands in for the same file (same hash as the backed-up one).
      final out = await target.service.reattachFile(
        book,
        await target.pick('again.epub', target.fixture('sample-book.epub')),
      );
      expect(out, isA<CompanionReattached>(), reason: '$out');
    })
    ..define(
      'the user deletes {string} with the option {string} off',
      (ctx, args) =>
          _deleteBook(ctx, args[0]! as String, alsoDeleteText: false),
    )
    ..define(
      'the user deletes {string} with the option {string} on',
      (ctx, args) => _deleteBook(ctx, args[0]! as String, alsoDeleteText: true),
    )
    ..define('the user exports a backup', (ctx, args) async {
      final s = _backup(ctx);
      s.backup = await s.source.export();
    })
    ..define(
      'the user links a MOBI whose header marks encryption to {string}',
      (ctx, args) => _linkFile(
        ctx,
        args[0]! as String,
        'book.mobi',
        mobiFile(encryption: 1),
      ),
    )
    ..define(
      'the user links a binary file with no recognised signature to {string}',
      (ctx, args) async {
        final bytes = File(
          '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/'
          'binary-named.txt',
        ).readAsBytesSync();
        _sniffWorld(ctx).fs
            .addFile('/picked/data.bin', Uint8List.fromList(bytes));
        await _sniffPath(ctx, '/picked/data.bin');
      },
    )
    ..define('the user links a file of {int} MB to {string}', (
      ctx,
      args,
    ) async {
      _sniffWorld(ctx).fs.addGeneratedFile(
        '/picked/big.epub',
        (args[0]! as int) * 1024 * 1024,
      );
      await _sniffPath(ctx, '/picked/big.epub');
    })
    ..define('the user links a valid text of {int} MB to {string}', (
      ctx,
      args,
    ) async {
      await _linkFile(
        ctx,
        args[1]! as String,
        'big.txt',
        _txtOfMegabytes(args[0]! as int),
      );
    })
    ..define(
      'the user links an EPUB that contains an entry named {string} to {string}',
      (ctx, args) => _guardArchive(ctx, epubWithEntryNamed(args[0]! as String)),
    )
    ..define(
      'the user links an EPUB that would expand beyond {int} MB to {string}',
      (ctx, args) =>
          _guardArchive(ctx, epubDeclaringExpansion(args[0]! as int)),
    )
    ..define(
      'the user links an EPUB whose encryption file declares content encryption other than font obfuscation to {string}',
      (ctx, args) => _drmEpub(ctx, adeptXml()),
    )
    ..define(
      'the user links an EPUB whose encryption file lists only font obfuscation to {string}',
      (ctx, args) => _linkFile(
        ctx,
        args[0]! as String,
        'obfuscated.epub',
        epubWithEncryptionXml(obfuscationOnlyXml()),
      ),
    )
    ..define(
      'the user links an EPUB whose only chapter declares recursive XML entities to {string}',
      (ctx, args) async {
        // The real XML parser is the converter's (text-reader 2.3); the
        // stand-in refuses any DOCTYPE or entity declaration.
        _link(ctx).w.converter.before = refuseXmlDeclarations;
        await _linkFile(
          ctx,
          args[0]! as String,
          'entities.epub',
          epubWithEntryReplaced(6, recursiveEntitiesChapter),
        );
      },
    )
    ..define(
      'the user links an EPUB with a compression ratio above {int} to {int} to {string}',
      (ctx, args) async {
        final bytes = epubWithHighRatioEntry();
        expect(
          entryRatio(bytes, 'OEBPS/bomb.xhtml'),
          greaterThan((args[0]! as int) / (args[1]! as int)),
        );
        await _guardArchive(ctx, bytes);
      },
    )
    ..define('the user links the TXT fixture {string} to {string}', (
      ctx,
      args,
    ) async {
      final name = args[0]! as String;
      final bytes = File(
        '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/'
        '$name',
      ).readAsBytesSync();
      final fs = MemoryImportFileSystem()..addFile('/in/$name', bytes);
      ctx.state['companion.decoded'] = await decodeTextFile(fs, '/in/$name');
    })
    ..define('the user opens the storage view of {string}', (ctx, args) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      final usage = LibraryStorageUsage(
        database: s.w.db,
        fileSystem: const IoImportFileSystem(),
        resolver: StorageResolver(FixedStorageRoot(s.w.storage)),
      );
      ctx.state[_storageViewKey] = await usage.bookUsage(bookId);
    })
    ..define(
      'the user selects the format filter {string}',
      (ctx, args) => _pending('the user selects the format filter {string}'),
    )
    ..define('the book {string} has no companion text', (ctx, args) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      expect(await s.w.service.linkOf(bookId), isNull);
    })
    ..define('the playback position of {string} is {int} seconds', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      final seconds = args[1]! as int;
      if (!s.acted) {
        // A Given: the book was listened to this far.
        await s.w.db.customStatement(
          'UPDATE progress SET position_ms = ? WHERE book_id = ?',
          [seconds * 1000, bookId],
        );
      }
      expect(await s.w.positionSeconds(bookId), seconds);
    })
    ..define(
      'the library contains the book {string} with edited metadata and {int} chapters',
      (ctx, args) async {
        await _link(ctx).book(
          args[0]! as String,
          author: 'Bram Stoker (edited)',
          coverPath: 'Covers/dracula-edited.jpg',
          chapters: args[1]! as int,
        );
      },
    )
    ..define('the user links the valid EPUB fixture {string} to {string}', (
      ctx,
      args,
    ) async {
      final name = args[0]! as String;
      await _linkFile(
        ctx,
        args[1]! as String,
        name,
        _link(ctx).w.fixture(name),
      );
    })
    ..define('the book {string} has exactly {int} linked text', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      _linked(s);
      final rows = [
        for (final r in await s.w.allTextRows())
          if (r.bookId == bookId) r,
      ];
      expect(rows, hasLength(args[1]! as int));
    })
    ..define('the library also contains the book {string}', (ctx, args) async {
      await _link(ctx).book(args[0]! as String, chapters: 2);
    })
    ..define('the user links the kept text of {string} to {string}', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      final from = await s.book(args[0]! as String);
      final to = await s.book(args[1]! as String);
      final kept = (await s.w.service.unlinkedTexts()).singleWhere(
        (t) => t.id == s.before!.id,
      );
      expect(from, isNotEmpty);
      s.outcome = await s.w.service.linkUnlinkedText(kept.id, bookId: to);
    })
    ..define('the user deletes the kept text of {string}', (ctx, args) async {
      final s = _link(ctx);
      expect(await s.w.service.deleteUnlinkedText(s.before!.id), isTrue);
    })
    ..define('the user links a new valid text to {string}', (ctx, args) async {
      final s = _link(ctx);
      s.w.converter.title = 'A new edition';
      await _linkFile(
        ctx,
        args[0]! as String,
        'new.epub',
        s.w.fixture('sample-book.epub'),
      );
    })
    ..define(
      'the chapter matches, correction points and reading position of {string} are restored',
      (ctx, args) async {
        final s = _link(ctx);
        final bookId = await s.book(args[0]! as String);
        expect(_linked(s).restored, isTrue);
        expect(s.w.hookRestored.last, isTrue);
        expect(s.dataBefore!.matches, greaterThan(0));
        expect(await s.w.bookData(bookId), s.dataBefore);
        expect(await s.w.manualMatches(bookId), greaterThan(0));
      },
    )
    ..define(
      'the book {string} has no chapter matches, correction points or reading position',
      (ctx, args) async {
        final s = _link(ctx);
        final bookId = await s.book(args[0]! as String);
        expect(_linked(s).restored, isFalse);
        expect(await s.w.bookData(bookId), (
          matches: 0,
          positions: 0,
          corrections: 0,
        ));
      },
    )
    ..define('the preserved data of {string} is removed', (ctx, args) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      expect(await s.w.bookData(bookId), (
        matches: 0,
        positions: 0,
        corrections: 0,
      ));
      expect(await s.w.db.preservedTextOf(bookId), isNull);
    })
    ..define('the book {string} has no linked text', (ctx, args) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      expect(await s.w.service.linkOf(bookId), isNull);
      expect(s.w.textDirectories(), isEmpty);
    })
    ..define(
      'the user unlinks the text of {string} and keeps the file',
      (ctx, args) => _unlink(ctx, args[0]! as String, UnlinkChoice.keepFile),
    )
    ..define(
      'the user unlinks the text of {string} and deletes the file',
      (ctx, args) => _unlink(ctx, args[0]! as String, UnlinkChoice.deleteFile),
    )
    ..define(
      'the title, author, cover, chapters and position of {string} are exactly as before',
      (ctx, args) async {
        final s = _link(ctx);
        final bookId = await s.book(args[0]! as String);
        expect(s.facts, isNotNull, reason: 'nothing was linked');
        expect(await s.w.audiobookFacts(bookId), s.facts);
      },
    )
    ..define('the file is treated as {string}', (ctx, args) {
      expect(
        _linked(_link(ctx)).link.format.wireName.toUpperCase(),
        args[0]! as String,
      );
    })
    ..define(
      'the user links the fixture {string} renamed to {string} to {string}',
      (ctx, args) => _linkFile(
        ctx,
        args[2]! as String,
        args[1]! as String,
        _link(ctx).w.fixture(args[0]! as String),
      ),
    )
    ..define(
      'the library contains the book {string} linked to a text',
      (ctx, args) => _givenLinked(ctx, args[0]! as String),
    )
    ..define(
      'the library contains the book {string} linked to a text with chapter matches',
      (ctx, args) => _givenLinked(ctx, args[0]! as String, withMatches: true),
    )
    ..define(
      'the library contains the book {string} linked to a text of {int} MB',
      (ctx, args) async {
        final bytes = List<int>.filled((args[1]! as int) * 1024 * 1024, 0x61);
        for (var i = 79; i < bytes.length; i += 80) {
          bytes[i] = 0x0A;
        }
        await _givenLinked(
          ctx,
          args[0]! as String,
          withMatches: true,
          bytes: bytes,
          name: 'big.txt',
        );
      },
    )
    ..define('the user links an EPUB with no readable chapters to {string}', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      // The converter finds no chapter in a book that is otherwise valid.
      // Replacing is confirmed in the UI; the domain answers the validation.
      s.w.converter.chapters = 0;
      await _linkFile(
        ctx,
        args[0]! as String,
        'empty.epub',
        s.w.fixture('sample-book.epub'),
        replace: true,
      );
    })
    ..define(
      'the user links a new valid text over the existing one and confirms the replacement',
      (ctx, args) async {
        final s = _link(ctx);
        s.w.converter.title = 'A new edition';
        await _linkFile(
          ctx,
          s.books.keys.single,
          'new.epub',
          s.w.fixture('sample-book.epub'),
          replace: true,
        );
      },
    )
    ..define(
      'the user links a DRM-protected file over the existing text and confirms the replacement',
      (ctx, args) async {
        final s = _link(ctx);
        await _linkFile(
          ctx,
          s.books.keys.single,
          'protected.epub',
          epubWithEncryptionXml(adeptXml()),
          replace: true,
        );
      },
    )
    ..define('the new text is the link of {string}', (ctx, args) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      final linked = _linked(s);
      expect(linked.link.id, isNot(s.before!.id));
      expect(await s.w.service.linkOf(bookId), linked.link);
    })
    ..define('the chapter matches of {string} are recomputed', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      final linked = _linked(s);
      // The old matches are gone and the matcher hook ran for the new text;
      // computing the matches is chapter matching (group 3).
      expect(await s.w.bookData(bookId), (
        matches: 0,
        positions: 0,
        corrections: 0,
      ));
      expect(s.w.hookCalls.last, (bookId, linked.link));
    })
    ..define('the chapter matches of {string} are unchanged', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      expect(s.dataBefore!.matches, greaterThan(0));
      expect(await s.w.bookData(bookId), s.dataBefore);
      expect(s.w.hookCalls.where((c) => c.$2.id != s.before!.id), isEmpty);
    })
    ..define('the old text appears under unlinked texts', (ctx, args) async {
      final s = _link(ctx);
      final unlinked = await s.w.service.unlinkedTexts();
      expect(unlinked.map((t) => t.id), contains(s.before!.id));
      expect(
        s.w.filesBelow('${s.w.textsDirectory}/${s.before!.id}'),
        contains('original.epub'),
      );
    })
    ..define('the previous link of {string} is unchanged', (ctx, args) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      expect(s.before, isNotNull);
      expect(await s.w.service.linkOf(bookId), s.before);
      expect(s.w.textDirectories(), [s.before!.id]);
      expect(s.w.stagingEmpty, isTrue);
    })
    ..define('the companion card state of {string} is {string}', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      final bookId = await s.book(args[0]! as String);
      final state = args[1]! as String;
      final link = await s.w.service.linkOf(bookId);
      final download = ctx.state[textDownloadWorldKey] as TextDownloadWorld?;
      if (download != null) {
        expect(await download.cardState(bookId), state);
        return;
      }
      switch (state) {
        case 'unlinked':
          expect(link, isNull);
        default:
          _pending('the companion card state of {string} is "$state"');
      }
    })
    ..define(
      'the file, the converted cache, the matches and the reading position are removed',
      (ctx, args) async {
        final s = _link(ctx);
        final bookId = await s.book(s.books.keys.single);
        expect(s.w.textDirectories(), isEmpty);
        expect(s.w.filesBelow(s.w.textsDirectory), isEmpty);
        expect(await s.w.allTextRows(), isEmpty);
        expect(await s.w.bookData(bookId), (
          matches: 0,
          positions: 0,
          corrections: 0,
        ));
      },
    )
    ..define('the storage usage of companion texts drops by {int} MB', (
      ctx,
      args,
    ) {
      final s = _link(ctx);
      // What the storage views add up is what is stored under Texts/.
      final drop = s.bytesBefore! - s.w.storedTextBytes();
      expect(drop, greaterThanOrEqualTo((args[0]! as int) * 1024 * 1024));
      expect(s.w.storedTextBytes(), 0);
    })
    ..define('an unlinked text {string} is stored on the device', (
      ctx,
      args,
    ) async {
      final s = _link(ctx);
      final bookId = await s.w.addBook('An earlier audiobook');
      s.w.converter.title = args[0]! as String;
      final source = await s.w.pick(
        'old.epub',
        s.w.fixture('sample-book.epub'),
      );
      final outcome = await s.w.service.link(source, bookId: bookId).outcome;
      expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
      await s.w.service.unlink(bookId, choice: UnlinkChoice.keepFile);
      s.unlinkedTextId = (outcome as CompanionLinked).link.id;
      s.preparesBefore = s.w.worker.prepares;
      s.bytesBefore = s.w.storedTextBytes();
    })
    ..define(
      'the user links the unlinked text {string} to {string} from the Link a text screen',
      (ctx, args) async {
        final s = _link(ctx);
        final bookId = await s.book(args[1]! as String);
        await s.act(bookId);
        final unlinked = await s.w.service.unlinkedTexts();
        final text = unlinked.singleWhere((t) => t.title == args[0]! as String);
        s.outcome = await s.w.service.linkUnlinkedText(text.id, bookId: bookId);
      },
    )
    ..define('no download or copy was started', (ctx, args) {
      final s = _link(ctx);
      expect(_linked(s).link.id, s.unlinkedTextId);
      expect(s.w.worker.prepares, s.preparesBefore);
      expect(s.w.storedTextBytes(), s.bytesBefore);
    });
}
