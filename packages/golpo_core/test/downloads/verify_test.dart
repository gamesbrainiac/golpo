@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

String _hex(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  final body = utf8.encode('the quick brown fox ' * 50);

  group('verifyByteStream', () {
    Stream<List<int>> chunks(List<int> b, int n) async* {
      for (var i = 0; i < b.length; i += n) {
        yield b.sublist(i, i + n > b.length ? b.length : i + n);
      }
    }

    test('match with size and hash, any hex case, any chunking', () async {
      for (final hash in [_hex(body), _hex(body).toUpperCase()]) {
        expect(
          await verifyByteStream(
            chunks(body, 7),
            sizeBytes: body.length,
            sha256Hex: hash,
          ),
          VerifyOutcome.match,
        );
      }
    });

    test('size only when the descriptor has no hash', () async {
      expect(
        await verifyByteStream(chunks(body, 64), sizeBytes: body.length),
        VerifyOutcome.match,
      );
    });

    test('short, long and wrong hash', () async {
      expect(
        await verifyByteStream(
          chunks(body, 64),
          sizeBytes: body.length + 1,
          sha256Hex: _hex(body),
        ),
        VerifyOutcome.short,
      );
      expect(
        await verifyByteStream(
          chunks(body, 64),
          sizeBytes: body.length - 1,
          sha256Hex: _hex(body),
        ),
        VerifyOutcome.long,
      );
      expect(
        await verifyByteStream(
          chunks(body, 64),
          sizeBytes: body.length,
          sha256Hex: _hex([...body.take(5), 0]),
        ),
        VerifyOutcome.hashMismatch,
      );
    });

    test('constant-time compare ignores case and rejects other lengths', () {
      expect(constantTimeHexEquals('ABcd', 'abCD'), isTrue);
      expect(constantTimeHexEquals('abcd', 'abce'), isFalse);
      expect(constantTimeHexEquals('abcd', 'abc'), isFalse);
    });
  });

  group('VerifyingFileFinisher', () {
    late Directory dir;
    late DownloadPaths paths;
    late VerifyingFileFinisher finisher;
    late DownloadManagerRig rig;
    late DownloadEntry entry;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('golpo-verify');
      paths = DownloadPaths(dir.path);
      finisher = VerifyingFileFinisher(paths: paths);
      rig = DownloadManagerRig(finisher: finisher, downloadsRoot: dir.path);
      await rig.enqueue(
        'A',
        descriptor: DownloadManagerRig.descriptor(sizes: [body.length]),
      );
      entry = (await rig.store.find(rig.idOf('A')))!.entry;
    });

    tearDown(() async {
      await rig.close();
      await dir.delete(recursive: true);
    });

    Future<DownloadFileEntry> fileWith({String? sha, String? code}) async {
      final f = (await rig.store.files(entry.id)).single;
      return DownloadFileEntry(
        entryId: f.entryId,
        ordinal: 0,
        state: DownloadFileState.verifying,
        sizeBytes: f.sizeBytes,
        sha256: sha,
        mimeType: f.mimeType,
        bytesDone: f.sizeBytes,
        attempts: 1,
        updatedAt: f.updatedAt,
        errorCode: code,
      );
    }

    Future<void> writePart(List<int> bytes) async {
      final part = File(paths.partFile(entry.id, 0));
      await part.parent.create(recursive: true);
      await part.writeAsBytes(bytes);
    }

    test('a match moves the part file to the staged place', () async {
      await writePart(body);
      final result = await finisher.verify(
        entry,
        await fileWith(sha: _hex(body)),
      );
      expect(result, isA<FileStepPassed>());
      expect(File(paths.partFile(entry.id, 0)).existsSync(), isFalse);
      expect(
        File(paths.stagedFile(entry.id, 0, 'mp3')).readAsBytesSync(),
        body,
      );
    });

    for (final (name, bytes) in [
      ('short', body.sublist(1)),
      ('long', [...body, 1]),
      ('wrong hash', [...body.take(5), 0, ...body.skip(6)]),
    ]) {
      test('$name: discarded once, then failed', () async {
        await writePart(bytes);
        final first = await finisher.verify(
          entry,
          await fileWith(sha: _hex(body)),
        );
        expect(first, isA<FileStepDiscard>());
        expect(File(paths.partFile(entry.id, 0)).existsSync(), isFalse);
        await writePart(bytes);
        final second = await finisher.verify(
          entry,
          await fileWith(sha: _hex(body), code: verifyMismatchCode(1)),
        );
        expect(
          second,
          isA<FileStepFailed>().having(
            (f) => f.errorCode,
            'errorCode',
            'verify-failed',
          ),
        );
        expect(File(paths.partFile(entry.id, 0)).existsSync(), isFalse);
        expect(
          File(paths.stagedFile(entry.id, 0, 'mp3')).existsSync(),
          isFalse,
        );
      });
    }

    test('a missing file is an I/O failure, not a mismatch', () async {
      final result = await finisher.verify(entry, await fileWith());
      expect(
        result,
        isA<FileStepFailed>().having(
          (f) => f.errorCode,
          'errorCode',
          VerifyingFileFinisher.ioErrorCode,
        ),
      );
    });

    test('abandon stops the worker and leaves the part file', () async {
      final verifier = _HeldVerifier();
      final slow = VerifyingFileFinisher(paths: paths, verifier: verifier);
      await writePart(body);
      final pending = slow.verify(entry, await fileWith());
      // Abandon only once the worker is really running: awaited, not slept.
      await verifier.entered.future.timeout(const Duration(seconds: 20));
      slow.abandon(entry.id, 0);
      expect(
        await pending,
        isA<FileStepFailed>().having(
          (f) => f.errorCode,
          'errorCode',
          VerifyingFileFinisher.stoppedCode,
        ),
      );
      expect(File(paths.partFile(entry.id, 0)).existsSync(), isTrue);
    });

    test('the isolate verifier checks a real file', () async {
      await writePart(body);
      const verifier = IsolateFileVerifier();
      final job = VerifyJob(
        path: paths.partFile(entry.id, 0),
        sizeBytes: body.length,
        sha256: _hex(body),
        chunkBytes: 100,
      );
      expect(await verifier.check(job), VerifyOutcome.match);
      expect(
        await verifier.check(VerifyJob(path: '${dir.path}/none', sizeBytes: 1)),
        VerifyOutcome.unreadable,
      );
    });

    test('a stopped isolate verification reports stopped', () async {
      await writePart(body);
      final job = VerifyJob(
        path: paths.partFile(entry.id, 0),
        sizeBytes: body.length,
      );
      final result = await const IsolateFileVerifier().check(
        job,
        stop: Future.value(),
      );
      expect(result, anyOf(VerifyOutcome.stopped, VerifyOutcome.match));
    });
  });
}

final class _HeldVerifier implements FileVerifier {
  /// Completes when [check] has been called (the worker has started).
  final entered = Completer<void>();

  @override
  Future<VerifyOutcome> check(VerifyJob job, {Future<void>? stop}) async {
    entered.complete();
    await stop;
    return VerifyOutcome.stopped;
  }
}
