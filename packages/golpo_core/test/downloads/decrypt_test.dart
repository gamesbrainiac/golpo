@Timeout(Duration(seconds: 30))
library;

// Host-side decryption (add-search-and-downloads task 3.9; design D9;
// downloads spec "Host-side decryption"): known-answer vectors, tag
// failures, the finisher's file and key handling, the manager's key
// deletion and a scan of everything a download produces for the key.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/decrypt_fixtures.dart';
import '../support/download_manager_rig.dart';

/// Decrypts [cipher] with [material] in chunks of [chunk] bytes.
Future<Uint8List> _decryptChunks(
  FileKeyMaterial material,
  List<int> cipher,
  int chunk,
) async {
  final d = await ChunkDecryptor.open(material);
  final out = BytesBuilder();
  for (var i = 0; i < cipher.length; i += chunk) {
    final end = i + chunk > cipher.length ? cipher.length : i + chunk;
    out.add(d.update(Uint8List.fromList(cipher.sublist(i, end))));
  }
  out.add(d.finish());
  d.wipe();
  return out.takeBytes();
}

// NIST SP 800-38A, F.5.1/F.5.2 (CTR-AES128) and F.5.5/F.5.6 (CTR-AES256).
const _ctrIv = 'f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff';
const _ctrPlain =
    '6bc1bee22e409f96e93d7e117393172a'
    'ae2d8a571e03ac9c9eb76fac45af8e51'
    '30c81c46a35ce411e5fbc1191a0a52ef'
    'f69f2445df4f9b17ad2b417be66c3710';
const _ctrVectors = [
  (
    ContentKeyScheme.aes128Ctr,
    '2b7e151628aed2a6abf7158809cf4f3c',
    '874d6191b620e3261bef6864990db6ce'
        '9806f66b7970fdff8617187bb9fffdff'
        '5ae4df3edbd5d35e5b4f09020db03eab'
        '1e031dda2fbe03d1792170a0f3009cee',
  ),
  (
    ContentKeyScheme.aes256Ctr,
    '603deb1015ca71be2b73aef0857d7781'
        '1f352c073b6108d72d9810a30914dff4',
    '601ec313775789a5b7a7f504bbf3d228'
        'f443e3ca4d62b59aca84e990cacaf5c5'
        '2b0930daa23de94ce87017ba2d84988d'
        'dfc9c58db67aada613c2dd08457941a6',
  ),
];

// The GCM specification's test vectors (McGrew and Viega, "The Galois/
// Counter Mode of Operation", test cases 14 and 15: AES-256, 96-bit IV, no
// associated data), as files: ciphertext then tag.
const _gcmVectors = [
  (
    '0000000000000000000000000000000000000000000000000000000000000000',
    '000000000000000000000000',
    '00000000000000000000000000000000',
    'cea7403d4d606b6e074ec5d3baf39d18',
    'd0d1c8a799996bf0265b98b5d48ab919',
  ),
  (
    'feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308',
    'cafebabefacedbaddecaf888',
    'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72'
        '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255',
    '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa'
        '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad',
    'b094dac5d93471bdec1a502270e3cc6c',
  ),
];

void main() {
  group('known-answer vectors', () {
    for (final (scheme, key, cipher) in _ctrVectors) {
      test('${scheme.wireName}: NIST SP 800-38A, any chunking', () async {
        final m = FileKeyMaterial(
          scheme: scheme,
          key: hexBytes(key),
          iv: hexBytes(_ctrIv),
        );
        for (final chunk in [1, 7, 16, 17, 64]) {
          final plain = await _decryptChunks(m, hexBytes(cipher), chunk);
          expect(hexText(plain), _ctrPlain, reason: 'chunk $chunk');
        }
      });
    }

    test('aes-128-ctr: the counter carries over all 128 bits', () async {
      // Block 0 of the counter ff..ff, then block 1 at 00..00.
      final key = hexBytes('2b7e151628aed2a6abf7158809cf4f3c');
      final iv = Uint8List(16)..fillRange(0, 16, 0xff);
      final plain = Uint8List(32);
      final cipher = await _decryptChunks(
        FileKeyMaterial(scheme: ContentKeyScheme.aes128Ctr, key: key, iv: iv),
        plain,
        5,
      );
      // AES(K, 00..00) is the second keystream block.
      final zeroBlock = await _decryptChunks(
        FileKeyMaterial(
          scheme: ContentKeyScheme.aes128Ctr,
          key: key,
          iv: Uint8List(16),
        ),
        Uint8List(16),
        16,
      );
      expect(cipher.sublist(16), zeroBlock);
    });

    for (final (i, (key, iv, plain, cipher, tag)) in _gcmVectors.indexed) {
      test('aes-256-gcm: GCM spec test case ${14 + i}', () async {
        final m = FileKeyMaterial(
          scheme: ContentKeyScheme.aes256Gcm,
          key: hexBytes(key),
          iv: hexBytes(iv),
        );
        for (final chunk in [1, 13, 16, 64]) {
          final out = await _decryptChunks(m, hexBytes(cipher + tag), chunk);
          expect(hexText(out), plain, reason: 'chunk $chunk');
        }
      });
    }

    test('aes-256-gcm agrees with a second implementation', () async {
      final file = encryptGcm(
        fixturePlaintext,
        recognisableKey,
        recognisableGcmIv,
      );
      // pointycastle's GCM is only right on block boundaries; the
      // decryptor must hide that for any chunking.
      for (final chunk in [1, 3, 15, 16, 17, 31, 33, 100, 1000, 4096, 6000]) {
        expect(
          await _decryptChunks(gcmMaterial(), file, chunk),
          fixturePlaintext,
          reason: 'chunk $chunk',
        );
      }
    });
  });

  group('authentication failures (aes-256-gcm)', () {
    final file = encryptGcm(
      fixturePlaintext,
      recognisableKey,
      recognisableGcmIv,
    );
    final cases = {
      'a flipped ciphertext bit': (flipBit(file, 100), gcmMaterial()),
      'a flipped tag bit': (flipBit(file, file.length - 1), gcmMaterial()),
      'a truncated file': (file.sublist(0, file.length - 1), gcmMaterial()),
      'a file shorter than its tag': (file.sublist(0, 15), gcmMaterial()),
      'a wrong key': (file, gcmMaterial(key: List.filled(32, 1))),
      'a wrong IV': (
        file,
        FileKeyMaterial(
          scheme: ContentKeyScheme.aes256Gcm,
          key: recognisableKey,
          iv: List.filled(12, 3),
        ),
      ),
    };
    for (final MapEntry(key: name, value: (bytes, material)) in cases.entries) {
      test('$name fails', () async {
        await expectLater(
          _decryptChunks(material, bytes, 256),
          throwsA(isA<ContentAuthenticationFailed>()),
        );
      });
    }

    test('decryptFile leaves no output on a tag failure', () async {
      final dir = await Directory.systemTemp.createTemp('golpo-decrypt');
      addTearDown(() => dir.delete(recursive: true));
      final input = File('${dir.path}/in')..writeAsBytesSync(flipBit(file, 10));
      final out = '${dir.path}/out';
      final outcome = await decryptFile(
        DecryptJob(
          inputPath: input.path,
          outputPath: out,
          material: gcmMaterial(),
          chunkBytes: 100,
        ),
      );
      expect(outcome, DecryptOutcome.notAuthentic);
      expect(File(out).existsSync(), isFalse);
      expect(input.existsSync(), isTrue);
    });
  });

  group('decryptFile and IsolateFileDecryptor', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('golpo-decrypt');
    });
    tearDown(() => dir.delete(recursive: true));

    test('a CTR file decrypts in chunks in an isolate', () async {
      final input = File('${dir.path}/in')
        ..writeAsBytesSync(
          await encryptCtr(
            fixturePlaintext,
            recognisableKey,
            recognisableCtrIv,
          ),
        );
      final material = ctrMaterial();
      final outcome = await const IsolateFileDecryptor().decrypt(
        DecryptJob(
          inputPath: input.path,
          outputPath: '${dir.path}/out',
          material: material,
          chunkBytes: 333,
        ),
      );
      expect(outcome, DecryptOutcome.decrypted);
      expect(File('${dir.path}/out').readAsBytesSync(), fixturePlaintext);
    });

    test('a missing input is unreadable and leaves no output', () async {
      final outcome = await const IsolateFileDecryptor().decrypt(
        DecryptJob(
          inputPath: '${dir.path}/none',
          outputPath: '${dir.path}/out',
          material: ctrMaterial(),
        ),
      );
      expect(outcome, DecryptOutcome.unreadable);
      expect(File('${dir.path}/out').existsSync(), isFalse);
    });

    test('a stop ends it with no output left', () async {
      final input = File('${dir.path}/in')
        ..writeAsBytesSync(
          await encryptCtr(
            fixturePlaintext,
            recognisableKey,
            recognisableCtrIv,
          ),
        );
      final outcome = await const IsolateFileDecryptor().decrypt(
        DecryptJob(
          inputPath: input.path,
          outputPath: '${dir.path}/out',
          material: ctrMaterial(),
          chunkBytes: 16,
        ),
        stop: Future.value(),
      );
      if (outcome == DecryptOutcome.stopped) {
        expect(File('${dir.path}/out').existsSync(), isFalse);
      } else {
        // The worker can finish before the stop reaches it.
        expect(outcome, DecryptOutcome.decrypted);
      }
      expect(input.existsSync(), isTrue);
    });

    test('decryptFile wipes the job key', () async {
      final input = File('${dir.path}/in')..writeAsBytesSync([1, 2, 3]);
      final material = ctrMaterial();
      await decryptFile(
        DecryptJob(
          inputPath: input.path,
          outputPath: '${dir.path}/out',
          material: material,
        ),
      );
      expect(material.key.every((b) => b == 0), isTrue);
      expect(material.iv.every((b) => b == 0), isTrue);
    });
  });

  group('VerifyingFileFinisher.decrypt', () {
    late Directory dir;
    late DownloadPaths paths;
    late FakeDownloadKeyVault vault;
    late DownloadManagerRig rig;
    late DownloadEntry entry;
    late String part;
    late String staged;
    late String temp;

    Future<void> setUpEntry(ContentKeyScheme scheme) async {
      dir = await Directory.systemTemp.createTemp('golpo-decrypt');
      paths = DownloadPaths(dir.path);
      vault = FakeDownloadKeyVault();
      rig = DownloadManagerRig(downloadsRoot: dir.path);
      await rig.enqueue(
        'Enc',
        descriptor: DownloadDescriptor(
          files: [
            DownloadFile(
              url: Uri.https(rigFileHost, '/enc/0'),
              sizeBytes: 5016,
              mimeType: 'audio/mpeg',
            ),
          ],
          contentKey: ContentKey(
            scheme: scheme,
            key: recognisableKey,
            iv: scheme.isAuthenticated ? recognisableGcmIv : recognisableCtrIv,
          ),
        ),
      );
      entry = (await rig.store.find(rig.idOf('Enc')))!.entry;
      part = paths.partFile(entry.id, 0);
      staged = paths.stagedFile(entry.id, 0, 'mp3');
      temp = paths.decryptTempFile(paths.stagedFile(entry.id, 0, 'mp3'));
      await Directory(File(part).parent.path).create(recursive: true);
    }

    tearDown(() async {
      await rig.close();
      await dir.delete(recursive: true);
    });

    Future<DownloadFileEntry> file() async =>
        (await rig.store.files(entry.id)).single;

    VerifyingFileFinisher finisher({FileDecryptor? decryptor}) =>
        VerifyingFileFinisher(
          paths: paths,
          keys: vault,
          decryptor: decryptor ?? const IsolateFileDecryptor(),
        );

    String? codeOf(FileStepResult r) =>
        r is FileStepFailed ? r.errorCode : null;

    test('CTR: plain file staged, input and key deleted after', () async {
      await setUpEntry(ContentKeyScheme.aes256Ctr);
      File(part).writeAsBytesSync(
        await encryptCtr(fixturePlaintext, recognisableKey, recognisableCtrIv),
      );
      vault.put(entry.id, 0, ctrMaterial());
      final result = await finisher().decrypt(entry, await file());
      expect(result, isA<FileStepPassed>());
      expect(File(staged).readAsBytesSync(), fixturePlaintext);
      expect(File(part).existsSync(), isFalse);
      expect(File(temp).existsSync(), isFalse);
      expect(vault.holdsKeysOf(entry.id), isFalse);
      expect(vault.deletedFiles, ['${entry.id}/0']);
    });

    test('GCM: decrypts when the tag verifies', () async {
      await setUpEntry(ContentKeyScheme.aes256Gcm);
      File(part).writeAsBytesSync(
        encryptGcm(fixturePlaintext, recognisableKey, recognisableGcmIv),
      );
      vault.put(entry.id, 0, gcmMaterial());
      final result = await finisher().decrypt(entry, await file());
      expect(result, isA<FileStepPassed>());
      expect(File(staged).readAsBytesSync(), fixturePlaintext);
    });

    test('GCM tag failure: decrypt-failed, nothing staged, key kept', () async {
      await setUpEntry(ContentKeyScheme.aes256Gcm);
      final good = encryptGcm(
        fixturePlaintext,
        recognisableKey,
        recognisableGcmIv,
      );
      File(part).writeAsBytesSync(flipBit(good, good.length - 3));
      vault.put(entry.id, 0, gcmMaterial());
      final result = await finisher().decrypt(entry, await file());
      expect(codeOf(result), VerifyingFileFinisher.decryptFailedCode);
      expect(File(staged).existsSync(), isFalse);
      expect(File(temp).existsSync(), isFalse);
      expect(File(part).existsSync(), isTrue);
      expect(vault.holdsKeysOf(entry.id), isTrue);
    });

    test('no key, or a key of another scheme: decrypt-failed', () async {
      await setUpEntry(ContentKeyScheme.aes256Ctr);
      File(part).writeAsBytesSync([1, 2, 3]);
      expect(
        codeOf(await finisher().decrypt(entry, await file())),
        VerifyingFileFinisher.decryptFailedCode,
      );
      vault.put(entry.id, 0, gcmMaterial());
      expect(
        codeOf(await finisher().decrypt(entry, await file())),
        VerifyingFileFinisher.decryptFailedCode,
      );
      expect(File(temp).existsSync(), isFalse);
    });

    test('a failing key store or a missing input: decrypt-io-error', () async {
      await setUpEntry(ContentKeyScheme.aes256Ctr);
      vault.put(entry.id, 0, ctrMaterial());
      expect(
        codeOf(await finisher().decrypt(entry, await file())),
        VerifyingFileFinisher.decryptIoErrorCode,
      );
      File(part).writeAsBytesSync([1, 2, 3]);
      vault.readError = StateError('locked');
      expect(
        codeOf(await finisher().decrypt(entry, await file())),
        VerifyingFileFinisher.decryptIoErrorCode,
      );
    });

    test('abandon: decrypt-stopped, output removed, input kept', () async {
      await setUpEntry(ContentKeyScheme.aes256Ctr);
      File(part).writeAsBytesSync([1, 2, 3]);
      vault.put(entry.id, 0, ctrMaterial());
      final held = _HeldDecryptor();
      final f = finisher(decryptor: held);
      final pending = f.decrypt(entry, await file());
      await held.started.future;
      File(temp).writeAsBytesSync([9, 9]);
      f.abandon(entry.id, 0);
      expect(codeOf(await pending), VerifyingFileFinisher.decryptStoppedCode);
      expect(File(temp).existsSync(), isFalse);
      expect(File(staged).existsSync(), isFalse);
      expect(File(part).existsSync(), isTrue);
      expect(vault.holdsKeysOf(entry.id), isTrue);
    });

    test('abandoned after the worker finished: nothing moves', () async {
      await setUpEntry(ContentKeyScheme.aes256Ctr);
      File(part).writeAsBytesSync([1, 2, 3]);
      vault.put(entry.id, 0, ctrMaterial());
      final held = _HeldDecryptor(ignoreStop: true);
      final f = finisher(decryptor: held);
      final pending = f.decrypt(entry, await file());
      await held.started.future;
      File(temp).writeAsBytesSync([9, 9]);
      f.abandon(entry.id, 0);
      held.finish.complete(DecryptOutcome.decrypted);
      expect(codeOf(await pending), VerifyingFileFinisher.decryptStoppedCode);
      expect(File(temp).existsSync(), isFalse);
      expect(File(staged).existsSync(), isFalse);
      expect(File(part).existsSync(), isTrue);
    });

    test(
      'staged by an earlier run, input gone: verify and decrypt pass',
      () async {
        await setUpEntry(ContentKeyScheme.aes256Ctr);
        await Directory(File(staged).parent.path).create(recursive: true);
        File(staged).writeAsBytesSync(fixturePlaintext);
        vault.put(entry.id, 0, ctrMaterial());
        final f = finisher();
        expect(await f.verify(entry, await file()), isA<FileStepPassed>());
        expect(await f.decrypt(entry, await file()), isA<FileStepPassed>());
        expect(File(staged).readAsBytesSync(), fixturePlaintext);
        expect(vault.reads, isEmpty);
        expect(vault.holdsKeysOf(entry.id), isFalse);
      },
    );
  });

  group('the manager with real decryption', () {
    late Directory dir;
    late DownloadPaths paths;
    late FakeDownloadKeyVault vault;
    late DownloadManagerRig rig;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('golpo-decrypt');
      paths = DownloadPaths(dir.path);
      vault = FakeDownloadKeyVault();
      rig = DownloadManagerRig(
        downloadsRoot: dir.path,
        finisher: VerifyingFileFinisher(paths: paths, keys: vault),
        keyVault: vault,
        fileRemover: const IoDownloadFileRemover(),
      );
    });
    tearDown(() async {
      await rig.close();
      await dir.delete(recursive: true);
    });

    Future<String> enqueue(ContentKeyScheme scheme, List<int> served) async {
      await rig.enqueue(
        'Enc',
        descriptor: DownloadDescriptor(
          files: [
            DownloadFile(
              url: Uri.https(rigFileHost, '/enc/0'),
              sizeBytes: served.length,
              mimeType: 'audio/mpeg',
            ),
          ],
          contentKey: ContentKey(
            scheme: scheme,
            key: recognisableKey,
            iv: scheme.isAuthenticated ? recognisableGcmIv : recognisableCtrIv,
          ),
        ),
      );
      final id = rig.idOf('Enc');
      vault.put(id, 0, scheme.isAuthenticated ? gcmMaterial() : ctrMaterial());
      return id;
    }

    Future<void> transfer(String id, List<int> served) async {
      final part = File(paths.partFile(id, 0));
      await part.parent.create(recursive: true);
      await part.writeAsBytes(served);
      rig.engine.complete(rig.transferOf('Enc', 0));
      await rig.settle();
    }

    test('CTR: handed off as plain audio, every key deleted', () async {
      final served = await encryptCtr(
        fixturePlaintext,
        recognisableKey,
        recognisableCtrIv,
      );
      final id = await enqueue(ContentKeyScheme.aes256Ctr, served);
      List<int>? handedBytes;
      rig.audiobooks.onHandOff = (r) =>
          handedBytes = File(r.files.single.path).readAsBytesSync();
      await transfer(id, served);
      expect(handedBytes, fixturePlaintext);
      expect(
        (await rig.store.find(id))!.entry.state,
        DownloadEntryState.finished,
      );
      expect(vault.isEmpty, isTrue);
      expect(vault.deletedEntries, [id]);
    });

    test('GCM tag failure: needs attention, keys kept for retry', () async {
      final good = encryptGcm(
        fixturePlaintext,
        recognisableKey,
        recognisableGcmIv,
      );
      final bad = flipBit(good, 7);
      final id = await enqueue(ContentKeyScheme.aes256Gcm, bad);
      await transfer(id, bad);
      final record = (await rig.store.find(id))!;
      expect(record.entry.state, DownloadEntryState.needsAttention);
      expect(record.entry.stateReason, 'decrypt-failed');
      expect(record.files.single.state, DownloadFileState.failed);
      expect(File(paths.stagedFile(id, 0, 'mp3')).existsSync(), isFalse);
      expect(
        File(paths.decryptTempFile(paths.stagedFile(id, 0, 'mp3')))
            .existsSync(),
        isFalse,
      );
      expect(vault.holdsKeysOf(id), isTrue);
      // Retry downloads again; the good bytes then decrypt.
      expect(await rig.manager.retry(id), isA<ControlDone>());
      await rig.settle();
      List<int>? handedBytes;
      rig.audiobooks.onHandOff = (r) =>
          handedBytes = File(r.files.single.path).readAsBytesSync();
      await transfer(id, good);
      expect(handedBytes, fixturePlaintext);
      expect(vault.isEmpty, isTrue);
    });

    test('cancel deletes the keys', () async {
      final served = await encryptCtr(
        fixturePlaintext,
        recognisableKey,
        recognisableCtrIv,
      );
      final id = await enqueue(ContentKeyScheme.aes256Ctr, served);
      expect(await rig.manager.cancel(id), isA<ControlDone>());
      expect(vault.isEmpty, isTrue);
      expect(vault.deletedEntries, [id]);
      expect(Directory(paths.entryDirectory(id)).existsSync(), isFalse);
    });
  });

  group('descriptor checks', () {
    DownloadDescriptor gcm(List<int> sizes) => DownloadDescriptor(
      files: [
        for (final (i, s) in sizes.indexed)
          DownloadFile(
            url: Uri.https(rigFileHost, '/g/$i'),
            sizeBytes: s,
            mimeType: 'audio/mpeg',
          ),
      ],
      contentKey: ContentKey(
        scheme: ContentKeyScheme.aes256Gcm,
        key: recognisableKey,
        iv: recognisableGcmIv,
      ),
    );

    test('a GCM file must hold its tag and one byte', () {
      expect(checkDownloadDescriptor(gcm([17])), isNull);
      expect(
        checkDownloadDescriptor(gcm([17, 16])),
        DownloadLimitViolation.contentKeyMismatch,
      );
    });

    test('a GCM file over the limit is refused', () {
      expect(
        checkDownloadDescriptor(gcm([DownloadLimits.maxGcmFileBytes])),
        isNull,
      );
      expect(
        checkDownloadDescriptor(gcm([DownloadLimits.maxGcmFileBytes + 1])),
        DownloadLimitViolation.encryptedFileTooLarge,
      );
    });

    DownloadDescriptor perFile(List<List<int>?> ivs) => DownloadDescriptor(
      files: [
        for (final (i, iv) in ivs.indexed)
          DownloadFile(
            url: Uri.https(rigFileHost, '/p/$i'),
            sizeBytes: 100,
            mimeType: 'audio/mpeg',
            iv: iv,
          ),
      ],
      contentKey: ContentKey(
        scheme: ContentKeyScheme.aes256Ctr,
        key: recognisableKey,
        perFile: true,
      ),
    );

    test('per-file keys need an IV of the right length on every file', () {
      expect(checkDownloadDescriptor(perFile([List.filled(16, 1)])), isNull);
      for (final ivs in [
        [List.filled(16, 1), null],
        [List.filled(12, 1)],
      ]) {
        expect(
          checkDownloadDescriptor(perFile(ivs)),
          DownloadLimitViolation.contentKeyMismatch,
        );
      }
    });

    test('a file IV without a per-file key is refused', () {
      final plain = DownloadDescriptor(
        files: [
          DownloadFile(
            url: Uri.https(rigFileHost, '/x'),
            sizeBytes: 100,
            mimeType: 'audio/mpeg',
            iv: List.filled(16, 1),
          ),
        ],
      );
      expect(
        checkDownloadDescriptor(plain),
        DownloadLimitViolation.contentKeyMismatch,
      );
    });

    test('per-file material uses the file IV', () {
      final key = ContentKey(
        scheme: ContentKeyScheme.aes256Ctr,
        key: recognisableKey,
        perFile: true,
      );
      expect(FileKeyMaterial.fromContentKey(key), isNull);
      final m = FileKeyMaterial.fromContentKey(key, fileIv: recognisableCtrIv)!;
      expect(m.iv, recognisableCtrIv);
    });
  });

  test('no key, IV or plaintext in any log, error, text or row', () async {
    final logs = <String>[];
    final texts = <String>[];
    await runZoned(
      () => _everyPath(texts),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => logs.add(line),
      ),
    );
    final all = [...logs, ...texts].join('\n');
    expect(texts, isNotEmpty);
    final secrets = [
      ...secretForms(recognisableKey),
      ...secretForms(recognisableCtrIv),
      ...secretForms(recognisableGcmIv),
      ...secretForms(fixturePlaintext.sublist(0, 16)),
    ];
    for (final form in secrets) {
      expect(all.contains(form), isFalse, reason: 'found a secret form');
    }
  });
}

/// Runs every decryption path (success, tag failure, no key, store
/// failure, stop, cancel) and collects every text they produce: outcomes,
/// error codes, exception texts, `toString`s and every database row.
Future<void> _everyPath(List<String> texts) async {
  final dir = await Directory.systemTemp.createTemp('golpo-decrypt-scan');
  final paths = DownloadPaths(dir.path);
  final vault = FakeDownloadKeyVault();
  final rig = DownloadManagerRig(
    downloadsRoot: dir.path,
    finisher: VerifyingFileFinisher(paths: paths, keys: vault),
    keyVault: vault,
    fileRemover: const IoDownloadFileRemover(),
  );
  try {
    final ctrFile = await encryptCtr(
      fixturePlaintext,
      recognisableKey,
      recognisableCtrIv,
    );
    final gcmFile = encryptGcm(
      fixturePlaintext,
      recognisableKey,
      recognisableGcmIv,
    );
    final runs = <(String, ContentKeyScheme, List<int>, bool)>[
      ('ok-ctr', ContentKeyScheme.aes256Ctr, ctrFile, true),
      ('ok-gcm', ContentKeyScheme.aes256Gcm, gcmFile, true),
      ('bad-tag', ContentKeyScheme.aes256Gcm, flipBit(gcmFile, 3), true),
      ('no-key', ContentKeyScheme.aes256Ctr, ctrFile, false),
      ('cancel', ContentKeyScheme.aes256Ctr, ctrFile, true),
    ];
    for (final (title, scheme, served, withKey) in runs) {
      final key = ContentKey(
        scheme: scheme,
        key: recognisableKey,
        iv: scheme.isAuthenticated ? recognisableGcmIv : recognisableCtrIv,
      );
      final descriptor = DownloadDescriptor(
        files: [
          DownloadFile(
            url: Uri.https(rigFileHost, '/$title/0'),
            sizeBytes: served.length,
            mimeType: 'audio/mpeg',
          ),
        ],
        contentKey: key,
      );
      texts
        ..add('$key')
        ..add('$descriptor')
        ..add('${descriptor.files.single}')
        ..add('${await rig.enqueue(title, descriptor: descriptor)}');
      final id = rig.idOf(title);
      final material = FileKeyMaterial.fromContentKey(key)!;
      texts.add('$material');
      if (withKey) vault.put(id, 0, material);
      if (title == 'cancel') {
        texts.add('${await rig.manager.cancel(id)}');
        continue;
      }
      final part = File(paths.partFile(id, 0));
      await part.parent.create(recursive: true);
      await part.writeAsBytes(served);
      rig.engine.complete(rig.transferOf(title, 0));
      await rig.settle();
    }
    vault.readError = StateError('store locked');
    texts.add('${vault.readError}');
    try {
      await ChunkDecryptor.open(gcmMaterial()).then((d) {
        d.update(flipBit(gcmFile, 1));
        return d.finish();
      });
    } on Object catch (e) {
      texts.add('$e');
    }
    texts
      ..add(
        '${DecryptJob(inputPath: 'a', outputPath: 'b', material: ctrMaterial())}',
      )
      ..add('$vault')
      ..add(const ContentAuthenticationFailed().toString());
    for (final table in ['downloads', 'download_files']) {
      final rows = await rig.db.customSelect('SELECT * FROM $table').get();
      for (final row in rows) {
        texts.add(row.data.values.join('|'));
      }
    }
    for (final e in await rig.store.queue()) {
      texts.add(
        '${e.state} ${e.stateReason} ${e.attentionFix} ${e.encryptionScheme}',
      );
    }
  } finally {
    await rig.close();
    await dir.delete(recursive: true);
  }
}

/// A decryptor that waits: until stopped (then reports stopped), or with
/// [ignoreStop] until [finish] completes.
final class _HeldDecryptor implements FileDecryptor {
  _HeldDecryptor({this.ignoreStop = false});

  final bool ignoreStop;
  final Completer<void> started = Completer();
  final Completer<DecryptOutcome> finish = Completer();

  @override
  Future<DecryptOutcome> decrypt(DecryptJob job, {Future<void>? stop}) async {
    started.complete();
    if (ignoreStop) return finish.future;
    await stop;
    return DecryptOutcome.stopped;
  }
}
