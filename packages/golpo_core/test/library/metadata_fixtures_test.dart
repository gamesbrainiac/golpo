import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/fake_metadata_reader.dart';

final _audioDir = Directory(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio',
);

/// Files in the fixtures folder that are not audio fixtures.
const _notFixtures = {'generate.sh', 'generate-chapters.sh', 'manifest.json'};

List<Map<String, Object?>> _fixtures() {
  final manifest = jsonDecode(
    File('${_audioDir.path}/manifest.json').readAsStringSync(),
  ) as Map<String, Object?>;
  return (manifest['fixtures'] as List<Object?>)
      .cast<Map<String, Object?>>()
      .toList();
}

String _fileName(Map<String, Object?> entry) => entry['file']! as String;

void main() {
  group('audio fixture manifest', () {
    test('lists fixtures that all exist with the listed size and sha256', () {
      final fixtures = _fixtures();
      expect(fixtures, isNotEmpty);
      for (final entry in fixtures) {
        final file = File('${_audioDir.path}/${_fileName(entry)}');
        expect(file.existsSync(), isTrue, reason: _fileName(entry));
        expect(
          file.lengthSync(),
          entry['sizeBytes'],
          reason: '${_fileName(entry)} size',
        );
        expect(
          sha256Hex(file.readAsBytesSync()),
          entry['sha256'],
          reason: '${_fileName(entry)} sha256',
        );
      }
    });

    test('covers every supported audio format', () {
      final covered = {
        for (final entry in _fixtures())
          if (entry['format'] != null) entry['format'],
      };
      for (final format in AudioFormat.values) {
        expect(covered, contains(format.name), reason: format.name);
      }
    });

    test(
      'lists every file in the folder except the generator and manifest',
      () {
        final listed = {for (final entry in _fixtures()) _fileName(entry)};
        final onDisk = _audioDir
            .listSync()
            .whereType<File>()
            .map((f) => f.uri.pathSegments.last)
            .where((name) => !_notFixtures.contains(name));
        for (final name in onDisk) {
          expect(
            listed,
            contains(name),
            reason: '$name is not in manifest.json',
          );
        }
      },
    );

    test('each extension maps to the manifest format', () {
      for (final entry in _fixtures()) {
        final file = _fileName(entry);
        expect(
          AudioFormat.fromExtension(file),
          AudioFormat.values.byName(entry['format']! as String),
          reason: file,
        );
      }
    });

    test('expected durations are about one second (three for the chapter '
        'fixtures), except corrupt files', () {
      for (final entry in _fixtures()) {
        final expected = entry['expected'];
        if (expected == null) continue;
        final durationMs =
            (expected as Map<String, Object?>)['durationMs']! as int;
        final targetMs = _fileName(entry).startsWith('chapters') ? 3000 : 1000;
        expect(
          (durationMs - targetMs).abs(),
          lessThanOrEqualTo(150),
          reason: _fileName(entry),
        );
      }
    });

    test('corrupt fixture declares an expected error and no expected tags', () {
      final corrupt = _fixtures().singleWhere(
        (e) => _fileName(e) == 'corrupt.mp3',
      );
      expect(corrupt['expectedError'], 'corruptFile');
      expect(corrupt.containsKey('expected'), isFalse);
    });
  });

  group('AudioFormat.fromExtension', () {
    test('maps supported extensions case-insensitively', () {
      expect(AudioFormat.fromExtension('book.mp3'), AudioFormat.mp3);
      expect(AudioFormat.fromExtension('Book.M4B'), AudioFormat.m4b);
      expect(AudioFormat.fromExtension('.m4a'), AudioFormat.m4a);
      expect(AudioFormat.fromExtension('OPUS'), AudioFormat.opus);
      expect(AudioFormat.fromExtension('x.flac'), AudioFormat.flac);
      expect(AudioFormat.fromExtension('x.WAV'), AudioFormat.wav);
      expect(AudioFormat.fromExtension('x.aac'), AudioFormat.aac);
    });

    test('returns null for unknown or unsupported extensions', () {
      expect(AudioFormat.fromExtension('movie.mp4'), isNull);
      expect(AudioFormat.fromExtension('track.ogg'), isNull);
      expect(AudioFormat.fromExtension('notes.txt'), isNull);
      expect(AudioFormat.fromExtension('no-extension'), isNull);
      expect(AudioFormat.fromExtension(''), isNull);
    });
  });

  group('sha256Hex', () {
    test('matches the published test vectors', () {
      expect(
        sha256Hex(<int>[]),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });
  });

  group('FakeMetadataReader', () {
    final tagged = AudioMetadata(
      format: AudioFormat.mp3,
      duration: const Duration(seconds: 1),
      title: 'Fixture Title',
      author: 'Fixture Author',
      album: 'Fixture Album',
      trackNumber: 1,
    );

    test('returns the configured metadata for a path', () async {
      final reader = FakeMetadataReader({'/books/tagged.mp3': tagged});
      expect(await reader.read('/books/tagged.mp3'), tagged);
    });

    test('throws the configured error for a path', () async {
      final reader = FakeMetadataReader({
        '/books/corrupt.mp3': const MetadataReadException(
          MetadataReadErrorKind.corruptFile,
          'bad frames',
        ),
      });
      await expectLater(
        reader.read('/books/corrupt.mp3'),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.corruptFile,
          ),
        ),
      );
    });

    test('throws fileNotFound for an unknown path', () async {
      final reader = FakeMetadataReader({'/books/tagged.mp3': tagged});
      await expectLater(
        reader.read('/books/missing.mp3'),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.fileNotFound,
          ),
        ),
      );
    });

    test('records every requested path, including failing ones', () async {
      final reader = FakeMetadataReader({'/books/tagged.mp3': tagged});
      await reader.read('/books/tagged.mp3');
      await expectLater(
        reader.read('/books/missing.mp3'),
        throwsA(isA<MetadataReadException>()),
      );
      expect(reader.requestedPaths, [
        '/books/tagged.mp3',
        '/books/missing.mp3',
      ]);
    });
  });
}

/// SHA-256 of [bytes] as lowercase hex, for comparing fixtures to the manifest.
String sha256Hex(List<int> bytes) {
  const mask = 0xffffffff;
  final k = <int>[
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];
  final h = <int>[
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ];
  int rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & mask;

  final padded = <int>[...bytes, 0x80];
  while (padded.length % 64 != 56) {
    padded.add(0);
  }
  final bitLength = bytes.length * 8;
  for (var shift = 56; shift >= 0; shift -= 8) {
    padded.add((bitLength >> shift) & 0xff);
  }

  final w = List<int>.filled(64, 0);
  for (var offset = 0; offset < padded.length; offset += 64) {
    for (var i = 0; i < 16; i++) {
      final j = offset + i * 4;
      w[i] =
          (padded[j] << 24) |
          (padded[j + 1] << 16) |
          (padded[j + 2] << 8) |
          padded[j + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & mask;
    }

    var a = h[0];
    var b = h[1];
    var c = h[2];
    var d = h[3];
    var e = h[4];
    var f = h[5];
    var g = h[6];
    var hh = h[7];
    for (var i = 0; i < 64; i++) {
      final bigS1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e) & g);
      final t1 = (hh + bigS1 + ch + k[i] + w[i]) & mask;
      final bigS0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (bigS0 + maj) & mask;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & mask;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & mask;
    }
    final working = [a, b, c, d, e, f, g, hh];
    for (var i = 0; i < 8; i++) {
      h[i] = (h[i] + working[i]) & mask;
    }
  }
  return h.map((v) => v.toRadixString(16).padLeft(8, '0')).join();
}
