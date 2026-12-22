// Staged files carry their extension (task SRD-340): one core function names
// them, an entry staged under the old name still finishes, a file of an
// unknown audio type needs attention, and no download code makes a symbolic
// link.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:isolate';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/import_test_file_systems.dart';

void main() {
  group('stagedExtensionForMime', () {
    test('audio types the importer knows', () {
      const expected = {
        'audio/mpeg': 'mp3',
        'AUDIO/MP3': 'mp3',
        'audio/mp4': 'm4a',
        'audio/x-m4a': 'm4a',
        'audio/x-m4b': 'm4b',
        'audio/aac': 'aac',
        'audio/flac': 'flac',
        'audio/ogg': 'opus',
        'audio/wav': 'wav',
        'audio/mpeg; charset=binary': 'mp3',
      };
      expected.forEach((mime, extension) {
        expect(
          stagedExtensionForMime(DownloadKind.audiobook, mime),
          extension,
          reason: mime,
        );
      });
    });

    test('every audio extension is one the library imports', () {
      for (final mime in const [
        'audio/mpeg',
        'audio/mp4',
        'audio/x-m4b',
        'audio/aac',
        'audio/flac',
        'audio/ogg',
        'audio/wav',
      ]) {
        final extension = stagedExtensionForMime(DownloadKind.audiobook, mime);
        expect(AudioFormat.fromExtension(extension!), isNotNull, reason: mime);
      }
    });

    test('an unknown audiobook type names no extension', () {
      for (final mime in const [
        'application/octet-stream',
        'video/mp4',
        'text/plain',
        'audio/x-unknown',
      ]) {
        expect(
          stagedExtensionForMime(DownloadKind.audiobook, mime),
          isNull,
          reason: mime,
        );
      }
    });

    test('text types, and the sniffed fallback for the rest', () {
      expect(
        stagedExtensionForMime(DownloadKind.text, 'application/epub+zip'),
        'epub',
      );
      expect(
        stagedExtensionForMime(
          DownloadKind.text,
          'application/x-mobipocket-ebook',
        ),
        'mobi',
      );
      expect(stagedExtensionForMime(DownloadKind.text, 'text/plain'), 'txt');
      expect(
        stagedExtensionForMime(DownloadKind.text, 'application/octet-stream'),
        textFallbackExtension,
      );
    });
  });

  group('the finisher', () {
    late Directory dir;
    late DownloadPaths paths;
    late VerifyingFileFinisher finisher;
    late DownloadManagerRig rig;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('golpo-staged-naming');
      paths = DownloadPaths(dir.path);
      finisher = VerifyingFileFinisher(paths: paths);
      rig = DownloadManagerRig(finisher: finisher, downloadsRoot: dir.path);
    });

    tearDown(() async {
      await rig.close();
      await dir.delete(recursive: true);
    });

    Future<(DownloadEntry, DownloadFileEntry)> stagedPart(
      String mime,
      List<int> body,
    ) async {
      await rig.enqueue(
        'A',
        descriptor: DownloadDescriptor(
          files: [
            DownloadFile(
              url: Uri.https(rigFileHost, '/a/0'),
              sizeBytes: body.length,
              mimeType: mime,
            ),
          ],
        ),
      );
      final record = (await rig.store.find(rig.idOf('A')))!;
      final part = File(paths.partFile(record.entry.id, 0));
      await part.parent.create(recursive: true);
      await part.writeAsBytes(body);
      return (record.entry, record.files.single);
    }

    test(
      'stages `<n>.<ext>` from the MIME type, nothing extensionless',
      () async {
        final (entry, file) = await stagedPart('audio/mp4', [1, 2, 3, 4]);
        expect(await finisher.verify(entry, file), isA<FileStepPassed>());
        final names = Directory('${paths.entryDirectory(entry.id)}/staged')
            .listSync()
            .map((e) => e.path.split('/').last)
            .toList();
        expect(names, ['0.m4a']);
      },
    );

    test(
      'an unknown audio type fails with a plain code, bytes untouched',
      () async {
        final (entry, file) = await stagedPart('application/octet-stream', [
          1,
          2,
          3,
          4,
        ]);
        final result = await finisher.verify(entry, file);
        expect(result, isA<FileStepFailed>());
        expect((result as FileStepFailed).errorCode, unsupportedFormatCode);
        expect(File(paths.partFile(entry.id, 0)).existsSync(), isTrue);
        expect(
          Directory('${paths.entryDirectory(entry.id)}/staged').existsSync(),
          isFalse,
        );
      },
    );

    test(
      'the manager shows it as needing attention, with Remove only',
      () async {
        final unknown = DownloadDescriptor(
          files: [
            DownloadFile(
              url: Uri.https(rigFileHost, '/b/0'),
              sizeBytes: 4,
              mimeType: 'application/octet-stream',
            ),
          ],
        );
        await rig.enqueue('B', descriptor: unknown);
        final id = rig.idOf('B');
        await File(paths.partFile(id, 0)).parent.create(recursive: true);
        await File(paths.partFile(id, 0)).writeAsBytes([1, 2, 3, 4]);
        await rig.completeFile('B', 0);
        final entry = (await rig.store.find(id))!.entry;
        expect(entry.state, DownloadEntryState.needsAttention);
        expect(entry.stateReason, unsupportedFormatCode);
        expect(entry.attentionFix, textRemoveFix);
      },
    );
  });

  test('an entry staged under the old name is renamed at launch, and '
      'its file is not downloaded again', () async {
    final mem = MemoryImportFileSystem();
    final rig = DownloadManagerRig(fileSystem: mem);
    addTearDown(rig.close);
    final descriptor = DownloadManagerRig.descriptor(slug: 'Old', files: 2);
    await rig.enqueue('Old', descriptor: descriptor);
    await rig.completeFile('Old', 0);
    final id = rig.idOf('Old');
    rig.pluginDescriptors[id] = descriptor;
    final paths = DownloadPaths('/downloads');
    // What the previous app version left: `staged/0`.
    mem.addFile(paths.legacyStagedFile(id, 0), [1, 2, 3]);
    await rig.kill();
    final startedBefore = rig.engine.started.length;

    await rig.launch();

    expect(mem.filesUnder('/downloads'), [paths.stagedFile(id, 0, 'mp3')]);
    expect(rig.engine.started.skip(startedBefore).map((r) => r.ordinal), [
      1,
    ], reason: 'only the unfinished file starts again');
  });

  test('an old-name staged entry that needs attention is renamed too, so its '
      'retry hands over files that exist', () async {
    final mem = MemoryImportFileSystem();
    final rig = DownloadManagerRig(fileSystem: mem);
    addTearDown(rig.close);
    await rig.enqueue('Old');
    final id = rig.idOf('Old');
    final paths = DownloadPaths('/downloads');
    mem.addFile(paths.legacyStagedFile(id, 0), [1, 2, 3]);
    await rig.reconciler.reconcile();
    expect(mem.filesUnder('/downloads'), [paths.stagedFile(id, 0, 'mp3')]);
  });

  test('no download code makes a symbolic link', () async {
    // Found from the package, not the working directory (the gates run the
    // tests from the repository root and from the package).
    final lib = await Isolate.resolvePackageUri(
      Uri.parse('package:golpo_core/golpo_core.dart'),
    );
    final core = File.fromUri(lib!).parent.parent.path;
    final roots = [
      Directory('$core/lib/src/downloads'),
      Directory('$core/../../app/lib/features/downloads'),
    ];
    final offenders = <String>[];
    var scanned = 0;
    for (final root in roots) {
      expect(root.existsSync(), isTrue, reason: root.path);
      for (final f in root.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        scanned++;
        final text = f.readAsStringSync();
        if (RegExp(r'\bLink\(').hasMatch(text)) {
          offenders.add(f.path);
        }
      }
    }
    expect(scanned, greaterThan(20));
    expect(offenders, isEmpty);
  });
}
