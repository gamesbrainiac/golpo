import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

/// Allowed difference between the manifest duration and the read duration.
/// Frame-based formats are exact to a frame (about 24 to 64 ms for the
/// fixtures' codecs), and the manifest comes from ffprobe, so 50 ms is the
/// tolerance that still catches a wrong header calculation.
const _tolerance = Duration(milliseconds: 50);

List<Map<String, Object?>> _manifest() =>
    ((jsonDecode(File('$_audioDir/manifest.json').readAsStringSync())
                as Map<String, Object?>)['fixtures']
            as List<Object?>)
        .cast<Map<String, Object?>>();

void main() {
  const reader = TagMetadataReader();

  group('golden metadata per fixture', () {
    for (final entry in _manifest()) {
      final file = entry['file']! as String;
      final expected = entry['expected'] as Map<String, Object?>?;
      if (expected == null) continue;

      test(file, () async {
        final metadata = await reader.read('$_audioDir/$file');

        expect(metadata.format.name, entry['format']);
        expect(metadata.title, expected['title'], reason: 'title');
        expect(metadata.author, expected['author'], reason: 'author');
        expect(metadata.album, expected['album'], reason: 'album');
        expect(metadata.trackNumber, expected['trackNumber'], reason: 'track');
        expect(metadata.narrator, expected['narrator'], reason: 'narrator');
        expect(metadata.year, expected['year'], reason: 'year');
        expect(metadata.discNumber, expected['discNumber'], reason: 'disc');
        expect(metadata.chapters, hasLength(expected['chapterCount']! as int));

        final expectedMs = expected['durationMs']! as int;
        final differenceMs = (metadata.duration.inMilliseconds - expectedMs)
            .abs();
        expect(
          differenceMs,
          lessThanOrEqualTo(_tolerance.inMilliseconds),
          reason: 'duration ${metadata.duration} vs ${expectedMs}ms',
        );

        final cover = metadata.cover;
        expect(cover != null, expected['hasCover'], reason: 'cover presence');
        if (cover != null) {
          expect(cover.mimeType, 'image/jpeg');
          final decoded = img.decodeJpg(cover.bytes)!;
          expect(decoded.width, expected['coverWidth']);
          expect(decoded.height, expected['coverHeight']);
          expect(
            decoded.width > decoded.height ? decoded.width : decoded.height,
            lessThanOrEqualTo(CoverLimits.maxEdge),
          );
        }
      });
    }
  });

  group('typed errors', () {
    final temp = Directory.systemTemp.createTempSync('golpo_reader_');
    tearDownAll(() => temp.deleteSync(recursive: true));

    for (final entry in _manifest()) {
      final kind = entry['expectedError'] as String?;
      if (kind == null) continue;
      test('${entry['file']} is $kind', () async {
        await expectLater(
          reader.read('$_audioDir/${entry['file']}'),
          throwsA(
            isA<MetadataReadException>().having(
              (e) => e.kind.name,
              'kind',
              kind,
            ),
          ),
        );
      });
    }

    test('a missing file is fileNotFound', () async {
      await expectLater(
        reader.read('${temp.path}/missing.mp3'),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.fileNotFound,
          ),
        ),
      );
    });

    test('a directory is fileNotFound', () async {
      await expectLater(
        reader.read(temp.path),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.fileNotFound,
          ),
        ),
      );
    });

    test('an unsupported extension is unsupportedFormat', () async {
      final path = '${temp.path}/notes.txt';
      File(path).writeAsStringSync('hello');
      await expectLater(
        reader.read(path),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.unsupportedFormat,
          ),
        ),
      );
    });

    test('an empty audio file is corruptFile', () async {
      final path = '${temp.path}/empty.m4b';
      File(path).writeAsBytesSync(const []);
      await expectLater(
        reader.read(path),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.corruptFile,
          ),
        ),
      );
    });

    test('text renamed to .aac is corruptFile', () async {
      final path = '${temp.path}/text.aac';
      File(path).writeAsStringSync('not audio at all' * 100);
      await expectLater(
        reader.read(path),
        throwsA(
          isA<MetadataReadException>().having(
            (e) => e.kind,
            'kind',
            MetadataReadErrorKind.corruptFile,
          ),
        ),
      );
    });
  });

  group('durations from frame headers', () {
    // Without a LAME tag the encoder delay and padding are unknown, so the
    // frame walk counts them: the 1 s fixture measures 1.080 s (30 frames).
    test('an MP3 with an ID3v2 tag in front is measured past the tag', () {
      final audio = File('$_audioDir/untagged-noxing.mp3').readAsBytesSync();
      final id3 = Uint8List.fromList([
        ...ascii.encode('ID3'),
        4, 0, 0, // version, flags
        0, 0, 0x08, 0x00, // 1024 bytes, syncsafe
        ...List.filled(1024, 0),
      ]);
      final temp = Directory.systemTemp.createTempSync('golpo_id3_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = '${temp.path}/prefixed.mp3';
      File(path).writeAsBytesSync([...id3, ...audio]);
      final duration = reader.readSync(path).duration;
      expect(duration, const Duration(milliseconds: 1080));
    });

    test('a concatenated MP3 sums both parts without a Xing header', () {
      final audio = File('$_audioDir/untagged-noxing.mp3').readAsBytesSync();
      final temp = Directory.systemTemp.createTempSync('golpo_cat_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = '${temp.path}/double.mp3';
      File(path).writeAsBytesSync([...audio, ...audio]);
      final duration = reader.readSync(path).duration;
      expect(duration, const Duration(milliseconds: 2160));
    });

    test('a concatenated ADTS stream sums both parts', () {
      final audio = File('$_audioDir/tagged.aac').readAsBytesSync();
      final temp = Directory.systemTemp.createTempSync('golpo_adts_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = '${temp.path}/double.aac';
      File(path).writeAsBytesSync([...audio, ...audio]);
      final single = reader.readSync('$_audioDir/tagged.aac').duration;
      expect(reader.readSync(path).duration, single * 2);
    });
  });

  group('metadata fallbacks', () {
    test('titleFromFileName drops directories and the last extension', () {
      expect(titleFromFileName('/books/story.mp3'), 'story');
      expect(titleFromFileName(r'C:\books\My.Story.m4b'), 'My.Story');
      expect(titleFromFileName('plain'), 'plain');
      expect(titleFromFileName('/books/.mp3'), '.mp3');
    });

    test(
      'bookTitleFor prefers the tag and falls back to the file name',
      () async {
        final tagged = await reader.read('$_audioDir/tagged.mp3');
        final untagged = await reader.read('$_audioDir/untagged.mp3');
        expect(bookTitleFor('/x/other.mp3', tagged), 'Fixture Title');
        expect(bookTitleFor('/x/story.mp3', untagged), 'story');
      },
    );
  });
}
