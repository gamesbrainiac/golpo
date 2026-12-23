@Timeout(Duration(seconds: 30))
library;

// A refresh that moves a file to another domain (add-librivox-debrid task
// 2.5; design D3; spec "A refresh that moves a file to another domain"): a
// file with partial bytes whose refreshed URL has a different registrable
// domain restarts from byte 0, its part file deleted from disk and its
// validators dropped; a refresh on the same registrable domain resumes as
// before; complete files are never downloaded again.

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_descriptor_source.dart';

/// Five 1000-byte files, file `i` at `https://<hosts[i]>/<slug>/<i>.mp3`.
DownloadDescriptor routed(
  String slug,
  List<String> hosts, {
  DateTime? expiry,
}) => DownloadDescriptor(
  files: [
    for (var i = 0; i < hosts.length; i++)
      DownloadFile(
        url: Uri.https(hosts[i], '/$slug/$i.mp3'),
        sizeBytes: 1000,
        mimeType: 'audio/mpeg',
      ),
  ],
  expiresAt: expiry,
);

List<String> five(String host) => List.filled(5, host);

void main() {
  group('downloadOriginDomain', () {
    test('subdomains of one registrable domain share it', () {
      expect(
        downloadOriginDomain(Uri.https('ia800.us.archive.org', '/a')),
        'archive.org',
      );
      expect(
        downloadOriginDomain(Uri.https('archive.org', '/a')),
        'archive.org',
      );
      expect(
        downloadOriginDomain(Uri.https('Nexus-1.WEUR.tb-cdn.st', '/a')),
        'tb-cdn.st',
      );
    });

    test('multi-label public suffixes are honoured', () {
      expect(
        downloadOriginDomain(Uri.https('a.files.example.co.uk', '/a')),
        'example.co.uk',
      );
      expect(
        downloadOriginDomain(Uri.https('one.github.io', '/a')),
        isNot(downloadOriginDomain(Uri.https('two.github.io', '/a'))),
      );
    });

    test('hosts without a registrable domain compare by host', () {
      expect(
        downloadOriginDomain(Uri.http('127.0.0.1:8080', '/a')),
        '127.0.0.1',
      );
      expect(downloadOriginDomain(Uri.http('LOCALHOST', '/a')), 'localhost');
    });
  });

  group('the manager', () {
    late DownloadManagerRig rig;

    setUp(() => rig = DownloadManagerRig());
    tearDown(() => rig.close());

    FakeDescriptorSource source() => rig.refreshSource;

    Future<List<DownloadFileEntry>> files(String title) async =>
        (await rig.store.find(rig.idOf(title)))!.files;

    /// Enqueues [title] on [hosts], completes files 0 to 3 and reports 500
    /// bytes of file 4 with ETag `"v1"` and a Last-Modified.
    Future<void> halfway(String title, List<String> hosts) async {
      await rig.enqueue(title, descriptor: routed(title, hosts));
      for (var i = 0; i < 4; i++) {
        await rig.completeFile(title, i);
      }
      rig.engine.emit(
        TransferProgress(
          rig.transferOf(title, 4),
          bytesDone: 500,
          etag: '"v1"',
          lastModified: 'Tue, 01 Dec 2026 00:00:00 GMT',
        ),
      );
      await rig.settle();
    }

    /// The link of file 4 is refused: the manager refreshes.
    Future<void> refuse(String title) async {
      rig.engine.fail(
        rig.transferOf(title, 4),
        TransferFailureKind.linkRejected,
      );
      await rig.settle();
    }

    test('a refused link refreshed onto another domain restarts the half '
        'file from byte 0 and keeps files 1 to 4 complete', () async {
      await halfway('A', five('archive.org'));
      final startsBefore = rig.engine.started.length;
      source().answer(routed('A', five('energycdn.com')));
      await refuse('A');

      expect(rig.engine.started, hasLength(startsBefore + 1));
      final restarted = rig.engine.started.last;
      expect(restarted.ordinal, 4);
      expect(restarted.url.host, 'energycdn.com');
      expect(restarted.offset, 0);
      expect(restarted.etag, isNull);
      expect(restarted.lastModified, isNull);

      final stored = await files('A');
      for (var i = 0; i < 4; i++) {
        expect(stored[i].state, DownloadFileState.complete, reason: 'file $i');
      }
      expect(stored[4].state, DownloadFileState.transferring);
      expect(stored[4].bytesDone, 0);
      expect(stored[4].etag, isNull);
      expect(stored[4].lastModified, isNull);
      expect(rig.remover.files, [
        DownloadPaths('/downloads').partFile(rig.idOf('A'), 4),
      ]);
    });

    test('complete files are never downloaded again, even when every URL '
        'moved', () async {
      await halfway('A', five('archive.org'));
      final ordinalsBefore = [for (final r in rig.engine.started) r.ordinal];
      source().answer(routed('A', five('energycdn.com')));
      await refuse('A');
      rig.engine.emit(
        TransferProgress(rig.transferOf('A', 4), bytesDone: 1000),
      );
      await rig.completeFile('A', 4);

      expect(ordinalsBefore, [0, 1, 2, 3, 4]);
      expect(
        [for (final r in rig.engine.started) r.ordinal],
        [0, 1, 2, 3, 4, 4],
      );
      expect(
        (await files('A')).map((f) => f.state),
        everyElement(DownloadFileState.complete),
      );
      expect(rig.remover.files, hasLength(1), reason: 'only file 4 restarted');
    });

    test('a refresh on the same registrable domain resumes from the saved '
        'offset with the validators, as before', () async {
      await halfway('A', five('ia800.us.archive.org'));
      source().answer(routed('A', five('ia601.us.archive.org')));
      await refuse('A');

      final resumed = rig.engine.started.last;
      expect(resumed.url.host, 'ia601.us.archive.org');
      expect(resumed.offset, 500);
      expect(resumed.etag, '"v1"');
      expect(resumed.lastModified, 'Tue, 01 Dec 2026 00:00:00 GMT');
      expect((await files('A'))[4].bytesDone, 500);
      expect(rig.remover.files, isEmpty);
    });

    test('an expired descriptor refreshed at resume onto another domain '
        'starts the paused file from 0', () async {
      await rig.enqueue(
        'A',
        descriptor: routed(
          'A',
          five('archive.org'),
          expiry: rig.clock.now().add(const Duration(minutes: 10)),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await rig.completeFile('A', i);
      }
      rig.engine.emit(
        TransferProgress(rig.transferOf('A', 4), bytesDone: 500, etag: '"v1"'),
      );
      await rig.settle();
      await rig.pause('A');
      rig.clock.advance(const Duration(minutes: 20));
      source().answer(routed('A', five('energycdn.com')));
      await rig.manager.resume(rig.idOf('A'));
      await rig.settle();

      expect(source().calls, hasLength(1));
      final restarted = rig.engine.started.last;
      expect(restarted.ordinal, 4);
      expect(restarted.offset, 0);
      expect(restarted.etag, isNull);
      expect((await files('A')).take(4).map((f) => f.state), [
        for (var i = 0; i < 4; i++) DownloadFileState.complete,
      ]);
    });

    test('only the files that moved restart; a file staying on its domain '
        'keeps its bytes', () async {
      // File 4 stays on archive.org, the rest (already complete) move.
      await halfway('A', five('archive.org'));
      source().answer(
        routed('A', [...List.filled(4, 'energycdn.com'), 'ia9.archive.org']),
      );
      await refuse('A');
      expect(rig.engine.started.last.offset, 500);
      expect(rig.remover.files, isEmpty);
    });

    test('bytes received after the restart count as progress: a later '
        'refusal refreshes again instead of failing the link', () async {
      await halfway('A', five('archive.org'));
      source()
        ..answer(routed('A', five('energycdn.com')))
        ..answer(routed('A', five('energycdn.com')));
      await refuse('A');
      rig.engine.emit(TransferProgress(rig.transferOf('A', 4), bytesDone: 300));
      await rig.settle();
      await refuse('A');

      expect(source().calls, hasLength(2));
      final again = rig.engine.started.last;
      expect(again.offset, 300, reason: 'same domain: resumes as before');
      expect((await files('A'))[4].state, DownloadFileState.transferring);
    });

    test('a link refused again with no byte since the restart fails as '
        'link-rejected', () async {
      await halfway('A', five('archive.org'));
      source().answer(routed('A', five('energycdn.com')));
      await refuse('A');
      await refuse('A');

      expect(source().calls, hasLength(1));
      final file = (await files('A'))[4];
      expect(file.state, DownloadFileState.failed);
      expect(
        file.errorCode,
        transferFailureCode(TransferFailureKind.linkRejected),
      );
    });
  });

  group('on disk', () {
    late Directory root;
    late DownloadManagerRig rig;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('golpo-dbr-205-');
      rig = DownloadManagerRig(
        downloadsRoot: root.path,
        fileRemover: const IoDownloadFileRemover(),
      );
    });

    tearDown(() async {
      await rig.close();
      await root.delete(recursive: true);
    });

    test('the partial bytes are removed from disk, not just ignored', () async {
      await rig.enqueue('A', descriptor: routed('A', five('archive.org')));
      for (var i = 0; i < 4; i++) {
        await rig.completeFile('A', i);
      }
      final paths = DownloadPaths(root.path);
      final part = File(paths.partFile(rig.idOf('A'), 4));
      await part.parent.create(recursive: true);
      await part.writeAsBytes(List.filled(500, 1));
      final kept = File(paths.partFile(rig.idOf('A'), 3));
      await kept.writeAsBytes(List.filled(1000, 2));
      rig.engine.emit(
        TransferProgress(rig.transferOf('A', 4), bytesDone: 500, etag: '"v1"'),
      );
      await rig.settle();
      var partAtRestart = true;
      rig.engine.beforeStart = (r) async => partAtRestart = await part.exists();
      rig.refreshSource.answer(routed('A', five('energycdn.com')));
      rig.engine.fail(rig.transferOf('A', 4), TransferFailureKind.linkRejected);
      await rig.settle();

      expect(rig.engine.started.last.offset, 0);
      expect(partAtRestart, isFalse, reason: 'deleted before the new start');
      expect(await part.exists(), isFalse);
      expect(await kept.exists(), isTrue, reason: 'other files untouched');
    });
  });
}
