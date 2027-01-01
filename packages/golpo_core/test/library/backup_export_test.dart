import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/backup_test_support.dart';
import '../support/import_test_file_systems.dart';

/// Regenerate the golden files with:
///   GOLPO_UPDATE_GOLDENS=1 fvm dart test test/library/backup_export_test.dart (any directory)
final _update = Platform.environment['GOLPO_UPDATE_GOLDENS'] == '1';
final _goldenDir = Directory(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/backup',
);

final _hasUnzip = () {
  try {
    return Process.runSync('unzip', ['-v']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

const _dest = '/out/golpo.backup.zip';

BackupExporter _exporter({
  required FakeLibrary library,
  FakeProgress? progress,
  FakeSettings? settings,
  required ImportFileSystem source,
  BackupSectionRegistry? registry,
  ZipDeflaterFactory? deflater,
  DateTime? now,
}) => BackupExporter(
  library: library,
  progress: progress ?? FakeProgress(),
  settings: settings ?? FakeSettings({}),
  storage: const StorageResolver(FixedStorageRoot(fixedRoot)),
  sourceFileSystem: source,
  now: () => now ?? fixedNow,
  appVersion: '1.2.3+4',
  schemaVersion: LibraryDatabase.currentSchemaVersion,
  registry: registry,
  deflater: deflater,
);

BackupSection _bookmarks({
  Future<BackupSectionExport> Function()? run,
  String id = 'bookmarks',
}) => FunctionBackupSection(
  id: id,
  version: 3,
  export: (_) async => run != null
      ? run()
      : const BackupSectionExport({
          'bookmarks': [
            {'bookId': 'b', 'positionMs': 5, 'note': 'x'},
          ],
        }),
);

Future<(BackupExportResult, CaptureFileSystem)> _run(
  BackupExporter exporter, {
  CaptureFileSystem? dest,
  Future<int?> Function()? free,
}) async {
  final fs = dest ?? CaptureFileSystem();
  final result = await exporter.export(
    BackupDestination(fileSystem: fs, path: _dest, freeSpaceBytes: free),
  );
  return (result, fs);
}

void _golden(String name, String actual) {
  final file = File('${_goldenDir.path}/$name');
  if (_update) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(actual);
  }
  expect(
    file.existsSync(),
    isTrue,
    reason: 'Missing golden $name; run with GOLPO_UPDATE_GOLDENS=1',
  );
  expect(actual, file.readAsStringSync(), reason: 'Golden $name differs');
}

void main() {
  group('golden fixture', () {
    test('manifest and sections equal the committed files', () async {
      final f = fixedLibrary();
      final registry = BackupSectionRegistry()..register(_bookmarks());
      final (result, fs) = await _run(
        _exporter(
          library: f.library,
          progress: f.progress,
          settings: f.settings,
          source: f.source,
          registry: registry,
        ),
      );
      expect(result, isA<BackupExported>());
      final zip = readZip(fs.bytesOf(_dest));
      expect(zip.keys.toList()..sort(), [
        'covers/22222222-0000-4000-8000-000000000001.jpg',
        'manifest.json',
        'sections/bookmarks.json',
        'sections/library.json',
        'sections/progress.json',
        'sections/settings.json',
      ]);
      _golden('manifest.json', zip['manifest.json']!.text);
      _golden('library.json', zip['sections/library.json']!.text);
      _golden('progress.json', zip['sections/progress.json']!.text);
      _golden('settings.json', zip['sections/settings.json']!.text);
      _golden('bookmarks.json', zip['sections/bookmarks.json']!.text);
    });

    test(
      'round trip: every entry parses and matches its manifest hash',
      () async {
        final f = fixedLibrary();
        final (result, fs) = await _run(
          _exporter(
            library: f.library,
            progress: f.progress,
            settings: f.settings,
            source: f.source,
          ),
        );
        final ok = result as BackupExported;
        expect(ok.itemCount, 4);
        expect(ok.bookCount, 2);
        expect(ok.coverCount, 1);
        final zip = readZip(fs.bytesOf(_dest));
        final manifest = zip['manifest.json']!.json! as Map<String, Object?>;
        expect(manifest['format'], 'golpo-backup');
        expect(manifest['formatVersion'], backupFormatVersion);
        expect(manifest['schemaVersion'], LibraryDatabase.currentSchemaVersion);
        expect(manifest['appVersion'], '1.2.3+4');
        expect(manifest['createdAt'], '2026-12-09T12:30:45.000Z');
        for (final s
            in (manifest['sections']! as List).cast<Map<String, Object?>>()) {
          final e = zip[s['entry']]!;
          expect(sha256.convert(e.bytes).toString(), s['sha256']);
          expect(e.bytes.length, s['size']);
          expect(e.json, isNotNull);
        }
        for (final c
            in (manifest['covers']! as List).cast<Map<String, Object?>>()) {
          expect(
            sha256.convert(zip[c['entry']]!.bytes).toString(),
            c['sha256'],
          );
        }
        final library = zip['sections/library.json']!.json! as Map;
        final items = (library['items']! as List).cast<Map<String, Object?>>();
        expect(
          [for (final i in items) i['title']],
          ['Series', 'Книга One', 'Loose Book', 'Empty'],
        );
        expect(items[1]['files'], hasLength(2));
        expect(
          items[1]['coverPath'],
          'Covers/22222222-0000-4000-8000-000000000001.jpg',
        );
        expect(fs.files, [_dest], reason: 'the .part file is gone');
      },
    );

    test('two exports with the same clock are byte-identical', () async {
      Future<Uint8List> once() async {
        final f = fixedLibrary();
        final registry = BackupSectionRegistry()..register(_bookmarks());
        final (_, fs) = await _run(
          _exporter(
            library: f.library,
            progress: f.progress,
            settings: f.settings,
            source: f.source,
            registry: registry,
          ),
        );
        return fs.bytesOf(_dest);
      }

      expect(await once(), await once());
    });

    test('deflate output is deterministic and reads back the same', () async {
      Future<Uint8List> once(ZipDeflaterFactory? d) async {
        final f = fixedLibrary();
        final (_, fs) = await _run(
          _exporter(
            library: f.library,
            progress: f.progress,
            settings: f.settings,
            source: f.source,
            deflater: d,
          ),
        );
        return fs.bytesOf(_dest);
      }

      final a = await once(createIoZipDeflater);
      expect(a, await once(createIoZipDeflater));
      final stored = readZip(await once(null));
      final deflated = readZip(a);
      expect(deflated['sections/library.json']!.method, 8);
      expect(
        deflated['covers/22222222-0000-4000-8000-000000000001.jpg']!.method,
        0,
      );
      for (final e in stored.values) {
        expect(deflated[e.name]!.bytes, e.bytes);
      }
    });
  });

  group('contents', () {
    test('no audio and no storage root anywhere in the archive', () async {
      final f = fixedLibrary();
      final (_, fs) = await _run(
        _exporter(
          library: f.library,
          progress: f.progress,
          settings: f.settings,
          source: f.source,
        ),
      );
      final bytes = fs.bytesOf(_dest);
      expect(
        bytes.length,
        lessThan(64 * 1024),
        reason: 'the 80 MB audio is out',
      );
      final zip = readZip(bytes);
      for (final name in zip.keys) {
        final lower = name.toLowerCase();
        expect(audioExtensions.any(lower.endsWith), isFalse, reason: name);
        expect(zip[name]!.size, lessThan(64 * 1024), reason: name);
      }
      final text = latin1.decode(bytes);
      expect(text.contains(fixedRoot), isFalse);
      expect(text.contains('/Books/'), isFalse);
      // File references stay relative.
      final library = zip['sections/library.json']!.json! as Map;
      for (final item
          in (library['items']! as List).cast<Map<String, Object?>>()) {
        for (final path in [
          item['coverPath'],
          for (final file
              in ((item['files'] as List?) ?? const [])
                  .cast<Map<String, Object?>>())
            file['relativePath'],
        ]) {
          if (path != null) {
            expect(RelativePath.tryParse(path as String)?.value, path);
          }
        }
      }
    });

    test(
      'a linked part carries its reference; a copied part does not',
      () async {
        final added = DateTime.utc(2026, 1, 2, 3, 4, 5);
        const linkedBook = '22222222-0000-4000-8000-0000000000a1';
        const copiedBook = '22222222-0000-4000-8000-0000000000a2';
        final linked = LibraryBook(
          id: linkedBook,
          parentId: null,
          sortOrder: 0,
          title: 'Linked',
          addedAt: added,
        );
        final copied = LibraryBook(
          id: copiedBook,
          parentId: null,
          sortOrder: 1,
          title: 'Copied',
          addedAt: added,
        );
        final library = FakeLibrary(
          {
            null: [linked, copied],
          },
          {
            linkedBook: BookDetails(
              book: linked,
              files: [
                BookFile(
                  id: '33333333-0000-4000-8000-0000000000a1',
                  index: 0,
                  relativePath: 'story.m4b',
                  durationMs: 60000,
                  sizeBytes: 5000,
                  link: LinkedLocation(
                    documentUri: 'content://docs.test/document/story.m4b',
                    grantUri: 'content://docs.test/tree/story',
                    displayName: 'story.m4b',
                    modifiedAt: DateTime.utc(2026, 1, 1, 0, 0, 1),
                  ),
                ),
              ],
              chapters: const [],
            ),
            copiedBook: BookDetails(
              book: copied,
              files: const [
                BookFile(
                  id: '33333333-0000-4000-8000-0000000000a2',
                  index: 0,
                  relativePath: 'part1.mp3',
                  durationMs: 1000,
                  sizeBytes: 100,
                ),
              ],
              chapters: const [],
            ),
          },
        );
        final (_, fs) = await _run(
          _exporter(library: library, source: MemoryImportFileSystem()),
        );
        final zip = readZip(fs.bytesOf(_dest));
        final items =
            (zip['sections/library.json']!.json! as Map)['items']! as List;
        final byTitle = {
          for (final i in items.cast<Map<String, Object?>>()) i['title']: i,
        };
        final linkedFile =
            ((byTitle['Linked']! as Map)['files']! as List).single as Map;
        expect(linkedFile, {
          'durationMs': 60000,
          'id': '33333333-0000-4000-8000-0000000000a1',
          'index': 0,
          'relativePath': 'story.m4b',
          'sizeBytes': 5000,
          'displayName': 'story.m4b',
          'documentUri': 'content://docs.test/document/story.m4b',
          'grantUri': 'content://docs.test/tree/story',
          'modifiedAtMs': DateTime.utc(
            2026,
            1,
            1,
            0,
            0,
            1,
          ).millisecondsSinceEpoch,
        });
        final copiedFile =
            ((byTitle['Copied']! as Map)['files']! as List).single as Map;
        expect(copiedFile.keys.toSet(), {
          'durationMs',
          'id',
          'index',
          'relativePath',
          'sizeBytes',
        });
      },
    );

    test(
      'secret settings and device paths are excluded, unknown keys kept',
      () async {
        final f = fixedLibrary();
        final (_, fs) = await _run(
          _exporter(
            library: f.library,
            progress: f.progress,
            settings: f.settings,
            source: f.source,
          ),
        );
        final zip = readZip(fs.bytesOf(_dest));
        final settings =
            (zip['sections/settings.json']!.json! as Map)['settings']! as Map;
        expect(settings.keys, ['library.sort', 'theme.mode', 'zz.future_key']);
        final manifest = zip['manifest.json']!.json! as Map;
        expect(manifest['excludedSettings'], [
          'plugin.apiToken',
          'watch.folder',
        ]);
        expect(
          utf8
              .decode(fs.bytesOf(_dest), allowMalformed: true)
              .contains('must-not-leave'),
          isFalse,
        );
      },
    );

    test(
      'download network settings stay out; other downloads keys go',
      () async {
        final f = fixedLibrary();
        final (_, fs) = await _run(
          _exporter(
            library: f.library,
            progress: f.progress,
            settings: FakeSettings({
              'downloads.wifiOnly': 'false',
              'downloads.network.org.golpo.librivox': 'wifi',
              'downloads.concurrent': '2',
              'theme.mode': 'dark',
            }),
            source: f.source,
          ),
        );
        final zip = readZip(fs.bytesOf(_dest));
        final settings =
            (zip['sections/settings.json']!.json! as Map)['settings']! as Map;
        expect(settings.keys, ['downloads.concurrent', 'theme.mode']);
        final manifest = zip['manifest.json']!.json! as Map;
        expect(
          manifest['excludedSettings'],
          containsAll([
            'downloads.network.org.golpo.librivox',
            'downloads.wifiOnly',
          ]),
        );
      },
    );

    test('isBackupSettingExcluded', () {
      expect(isBackupSettingExcluded('a.Password', 'x'), isTrue);
      expect(isBackupSettingExcluded('oauth.refresh', 'x'), isTrue);
      expect(isBackupSettingExcluded('plugin.torboxApiKey', 'x'), isTrue);
      expect(isBackupSettingExcluded('library.author_sort', 'x'), isFalse);
      expect(isBackupSettingExcluded('theme', 'x'), isFalse);
      expect(isBackupSettingExcluded(aiServerRecordSettingKey, 'x'), isTrue);
      expect(isBackupSettingExcluded(aiSourcesSettingKey, 'x'), isTrue);
      expect(isBackupSettingExcluded(summariesAheadSettingKey, 'x'), isTrue);
      // The theme mode is a user preference: it travels in backups (LIB-118).
      expect(isBackupSettingExcluded(themeModeSettingKey, 'dark'), isFalse);
      expect(isBackupSettingExcluded('downloads.wifiOnly', 'false'), isTrue);
      expect(
        isBackupSettingExcluded('downloads.network.org.golpo.x', 'wifi'),
        isTrue,
      );
      expect(
        isBackupSettingExcluded(
          'library.watchedFolderTreeUri',
          'content://com.android.externalstorage.documents/tree/primary%3AA',
        ),
        isTrue,
      );
      expect(isBackupSettingExcluded('updates.etag', '"x"'), isTrue);
      expect(isBackupSettingExcluded('download.handoff.k', 'b'), isTrue);
      expect(isBackupSettingExcluded('library.sort', 'title'), isFalse);
      expect(isBackupSettingExcluded('downloads.concurrent', '2'), isFalse);
      expect(isBackupSettingExcluded('downloads.wifi', 'x'), isFalse);
      expect(
        isBackupSettingExcluded('p', '/root/a', storageRootPath: '/root'),
        isTrue,
      );
      expect(
        isBackupSettingExcluded('p', '/rooty', storageRootPath: '/other'),
        isFalse,
      );
    });

    test('a cover missing from disk is skipped, the book is kept', () async {
      final f = fixedLibrary();
      final (result, fs) = await _run(
        _exporter(
          library: f.library,
          progress: f.progress,
          settings: f.settings,
          source: MemoryImportFileSystem(),
        ),
      );
      expect((result as BackupExported).coverCount, 0);
      expect(
        readZip(fs.bytesOf(_dest)).keys.where((k) => k.startsWith('covers/')),
        isEmpty,
      );
    });

    test('the progress store is flushed first', () async {
      final f = fixedLibrary();
      await _run(
        _exporter(library: f.library, progress: f.progress, source: f.source),
      );
      expect(f.progress.flushed, isTrue);
    });
  });

  group('optional sections', () {
    test('a registered section is written beside the library data', () async {
      final f = fixedLibrary();
      final registry = BackupSectionRegistry()
        ..register(
          _bookmarks(
            run: () async => BackupSectionExport(
              const {'k': 1},
              attachments: {
                'notes/a.txt': Uint8List.fromList([65, 66]),
              },
            ),
          ),
        );
      final (result, fs) = await _run(
        _exporter(library: f.library, source: f.source, registry: registry),
      );
      final ok = result as BackupExported;
      expect(ok.includedSections, [
        'library',
        'progress',
        'settings',
        'bookmarks',
      ]);
      expect(ok.skippedSections, isEmpty);
      final zip = readZip(fs.bytesOf(_dest));
      expect(zip['sections/bookmarks.json']!.text, '{"k":1}');
      expect(zip['sections/bookmarks/notes/a.txt']!.bytes, [65, 66]);
      final manifest = zip['manifest.json']!.json! as Map;
      final entry = (manifest['sections']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere((s) => s['id'] == 'bookmarks');
      expect(entry['version'], 3);
      expect(entry['required'], isFalse);
      expect(
        ((entry['attachments']! as List).single as Map)['entry'],
        'sections/bookmarks/notes/a.txt',
      );
    });

    test('a failing optional section is skipped and listed', () async {
      final f = fixedLibrary();
      final registry = BackupSectionRegistry()
        ..register(_bookmarks(run: () async => throw StateError('boom')))
        ..register(_bookmarks(id: 'alpha'))
        ..register(
          _bookmarks(
            id: 'badfile',
            run: () async => BackupSectionExport(
              null,
              attachments: {'../escape': Uint8List(1)},
            ),
          ),
        )
        ..register(
          _bookmarks(
            id: 'notjson',
            run: () async => const BackupSectionExport(Object()),
          ),
        );
      final (result, fs) = await _run(
        _exporter(library: f.library, source: f.source, registry: registry),
      );
      final ok = result as BackupExported;
      expect(ok.skippedSections.map((s) => s.id), [
        'badfile',
        'bookmarks',
        'notjson',
      ]);
      expect(ok.skippedSections.first.reason, contains('escape'));
      expect(ok.includedSections, ['library', 'progress', 'settings', 'alpha']);
      final zip = readZip(fs.bytesOf(_dest));
      expect(zip.containsKey('sections/bookmarks.json'), isFalse);
      expect(zip.containsKey('sections/alpha.json'), isTrue);
    });

    test('no registered section gives a core-only backup', () async {
      final f = fixedLibrary();
      final (result, fs) = await _run(
        _exporter(library: f.library, source: f.source),
      );
      expect((result as BackupExported).includedSections, [
        'library',
        'progress',
        'settings',
      ]);
      expect(fs.files, [_dest]);
    });

    test('registration rejects bad, reserved and duplicate ids', () {
      final r = BackupSectionRegistry()..register(_bookmarks());
      expect(() => r.register(_bookmarks()), throwsArgumentError);
      for (final id in [
        'library',
        'progress',
        'settings',
        'manifest',
        'Bad',
        '1x',
        '',
        'a/b',
      ]) {
        expect(
          () => r.register(_bookmarks(id: id)),
          throwsArgumentError,
          reason: id,
        );
      }
      expect(
        () => r.register(
          const FunctionBackupSection(id: 'v0', version: 0, export: _noExport),
        ),
        throwsArgumentError,
      );
      expect(r.sections.map((s) => s.id), ['bookmarks']);
    });

    test('a failing required section aborts and leaves no file', () async {
      final f = fixedLibrary();
      final (result, fs) = await _run(
        _exporter(
          library: f.library,
          progress: FakeProgress(const {}, true),
          source: f.source,
        ),
      );
      final failed = result as BackupFailed;
      expect(failed.kind, BackupFailureKind.requiredSectionFailed);
      expect(failed.sectionId, 'progress');
      expect(fs.files, isEmpty);
    });
  });

  group('empty library', () {
    test('succeeds with empty sections and the settings', () async {
      final (result, fs) = await _run(
        _exporter(
          library: FakeLibrary({}),
          settings: FakeSettings({'theme.mode': 'dark'}),
          source: MemoryImportFileSystem(),
        ),
      );
      final ok = result as BackupExported;
      expect((ok.itemCount, ok.bookCount, ok.coverCount), (0, 0, 0));
      final zip = readZip(fs.bytesOf(_dest));
      expect(zip['sections/library.json']!.text, '{"items":[]}');
      expect(zip['sections/progress.json']!.text, '{"progress":[]}');
      expect(
        zip['sections/settings.json']!.text,
        '{"settings":{"theme.mode":"dark"}}',
      );
    });
  });

  group('no space', () {
    test('reported before writing: typed result, nothing created', () async {
      final f = fixedLibrary();
      final (result, fs) = await _run(
        _exporter(library: f.library, source: f.source),
        free: () async => 100,
      );
      final r = result as BackupInsufficientStorage;
      expect(r.availableBytes, 100);
      expect(r.requiredBytes, greaterThan(100));
      expect(fs.files, isEmpty);
    });

    test('ample space passes the check', () async {
      final f = fixedLibrary();
      final (result, _) = await _run(
        _exporter(library: f.library, source: f.source),
        free: () async => 1 << 30,
      );
      expect(result, isA<BackupExported>());
    });

    test('a failing space probe does not block the export', () async {
      final f = fixedLibrary();
      final (result, _) = await _run(
        _exporter(library: f.library, source: f.source),
        free: () async => throw StateError('no api'),
      );
      expect(result, isA<BackupExported>());
    });

    test(
      'disk fills mid-write: typed result and the partial file is removed',
      () async {
        final f = fixedLibrary();
        final dest = CaptureFileSystem(capacityBytes: 100);
        final (result, fs) = await _run(
          _exporter(library: f.library, progress: f.progress, source: f.source),
          dest: dest,
        );
        expect(result, isA<BackupInsufficientStorage>());
        expect(fs.files, isEmpty);
      },
    );

    test('disk fills late (during the final flush of buffered data)', () async {
      final f = fixedLibrary();
      // The whole archive is small enough to sit in one buffer, so the only
      // write happens at the end.
      final probe = CaptureFileSystem();
      await _run(
        _exporter(library: f.library, source: f.source),
        dest: probe,
      );
      final size = probe.sizeOf(_dest)!;
      final dest = CaptureFileSystem(capacityBytes: size - 1);
      final (result, fs) = await _run(
        _exporter(library: f.library, source: f.source),
        dest: dest,
      );
      expect(result, isA<BackupInsufficientStorage>());
      expect(fs.files, isEmpty);
    });

    test('a rename failure is a write failure and cleans up', () async {
      final f = fixedLibrary();
      final dest = CaptureFileSystem()..failRename = true;
      final (result, fs) = await _run(
        _exporter(library: f.library, source: f.source),
        dest: dest,
      );
      expect((result as BackupFailed).kind, BackupFailureKind.writeFailed);
      expect(fs.files, isEmpty);
    });

    test('an existing backup is replaced only on success', () async {
      final f = fixedLibrary();
      final dest = CaptureFileSystem();
      await _run(
        _exporter(library: f.library, source: f.source),
        dest: dest,
      );
      final before = dest.bytesOf(_dest);
      final tight = CaptureFileSystem(capacityBytes: 100);
      await (await tight.createWrite(_dest)).close();
      final (result, _) = await _run(
        _exporter(library: f.library, source: f.source),
        dest: tight,
      );
      expect(result, isA<BackupInsufficientStorage>());
      expect(tight.files, [_dest], reason: 'the earlier file stays');
      expect(before, isNotEmpty);
    });
  });

  group('large library', () {
    test('50,000 books stream in bounded chunks', () async {
      final dest = CaptureFileSystem(keepBytes: false);
      final exporter = _exporter(
        library: FakeLibrary.generated(folders: 100, perFolder: 500),
        source: MemoryImportFileSystem(),
      );
      final result = await exporter.export(
        BackupDestination(fileSystem: dest, path: _dest),
      );
      final ok = result as BackupExported;
      expect(ok.bookCount, 50000);
      expect(ok.itemCount, 50100);
      expect(ok.sizeBytes, greaterThan(20 * 1024 * 1024));
      expect(dest.maxWrite, lessThanOrEqualTo(64 * 1024));
      expect(dest.sizeOf(_dest), ok.sizeBytes);
    }, timeout: const Timeout(Duration(minutes: 4)));
  });

  group('zip container', () {
    test('more than 65,535 entries use zip64 and read back', () async {
      final dest = CaptureFileSystem();
      final out = await dest.createWrite('/z');
      final zip = ZipStreamWriter(out, modified: fixedNow);
      for (var i = 0; i < 66000; i++) {
        await zip.addBytes('e/$i', [i & 0xFF]);
      }
      await zip.finish();
      final entries = readZip(dest.bytesOf('/z'));
      expect(entries, hasLength(66000));
      expect(entries['e/65999']!.bytes, [65999 & 0xFF]);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('unsafe entry names are refused', () async {
      final out = await CaptureFileSystem().createWrite('/z');
      final zip = ZipStreamWriter(out, modified: fixedNow);
      for (final n in ['', '/a', 'a/../b', 'a//b', r'a\b', 'a\n']) {
        await expectLater(zip.addBytes(n, [1]), throwsArgumentError, reason: n);
      }
    });

    test('unzip -t accepts stored and deflated archives', () async {
      final tmp = Directory.systemTemp.createTempSync('golpo_backup_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final f = fixedLibrary();
      final registry = BackupSectionRegistry()
        ..register(
          _bookmarks(
            run: () async => BackupSectionExport(
              const {'a': 1},
              attachments: {'x.bin': Uint8List.fromList(List.filled(5000, 7))},
            ),
          ),
        );
      for (final deflate in [false, true]) {
        final path = '${tmp.path}/b${deflate ? 'd' : 's'}.zip';
        final result =
            await _exporter(
              library: f.library,
              progress: f.progress,
              settings: f.settings,
              source: f.source,
              registry: registry,
              deflater: deflate ? createIoZipDeflater : null,
            ).export(
              BackupDestination(
                fileSystem: const IoImportFileSystem(),
                path: path,
              ),
            );
        expect(result, isA<BackupExported>());
        expect(File('$path.part').existsSync(), isFalse);
        final r = Process.runSync('unzip', ['-t', path]);
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(r.stdout, contains('No errors detected'));
      }
    }, skip: _hasUnzip ? false : 'unzip is not installed');

    test(
      'unzip -t accepts a zip64 archive',
      () async {
        final tmp = Directory.systemTemp.createTempSync('golpo_backup_');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final out = await const IoImportFileSystem().createWrite(
          '${tmp.path}/z.zip',
        );
        final zip = ZipStreamWriter(out, modified: fixedNow);
        for (var i = 0; i < 66000; i++) {
          await zip.addBytes('e/$i', [i & 0xFF], compress: false);
        }
        await zip.finish();
        await out.close();
        final r = Process.runSync('unzip', ['-t', '${tmp.path}/z.zip']);
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      },
      skip: _hasUnzip ? false : 'unzip is not installed',
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}

Future<BackupSectionExport> _noExport(BackupExportContext _) async =>
    const BackupSectionExport(null);
