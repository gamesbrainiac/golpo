@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_text.dart';

void main() {
  test('every file is pinned: https, one revision, size and SHA-256', () {
    final sha = RegExp(r'^[0-9a-f]{64}$');
    for (final pack in speechDataPacks) {
      expect(pack.codes, contains(pack.language));
      for (final file in pack.files) {
        final url = Uri.parse(file.url);
        expect(url.scheme, 'https');
        expect(url.host, speechDataHost);
        expect(url.hasQuery, isFalse);
        expect(
          url.path,
          contains('/resolve/688bb321efd4609a4ff1378647faba0a6ce4e48e/'),
        );
        expect(file.packedSha256, matches(sha));
        expect(file.sha256, matches(sha));
        expect(file.bytes, greaterThan(file.packedBytes));
      }
    }
  });

  test('English: 35 MB to download, 40 MB on the device', () {
    final english = speechDataPacks.single;
    expect(english.recogniser.packedBytes, 33400935);
    expect(
      english.recogniser.packedSha256,
      '5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53',
    );
    expect(english.voiceDetector.packedBytes, 1936861);
    expect(
      english.voiceDetector.packedSha256,
      '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13',
    );
    expect(speechDataSize(english.downloadBytes), '35 MB');
    expect(speechDataSize(english.installedBytes), '40 MB');
  });

  group('the language of a text', () {
    for (final tag in [
      'en',
      'EN',
      'en-GB',
      'en_US',
      ' en ',
      'eng',
      'en-Latn',
    ]) {
      test('"$tag" is English', () {
        final language = speechLanguageOf(tag);
        expect(language, isA<SpeechLanguageKnown>());
        expect((language as SpeechLanguageKnown).pack.language, 'en');
        expect(speechLanguageNotice(language), isNull);
      });
    }

    for (final (tag, name) in [
      ('da', 'Danish'),
      ('ru-RU', 'Russian'),
      ('enm', null),
      ('xx', null),
    ]) {
      test('"$tag" has no speech data', () {
        final language = speechLanguageOf(tag);
        expect(language, isA<SpeechLanguageWithoutData>());
        expect((language as SpeechLanguageWithoutData).name, name);
        expect(
          speechLanguageNotice(language),
          contains(name ?? 'the language of this text'),
        );
      });
    }

    for (final tag in [
      null,
      '',
      ' ',
      'und',
      'mul',
      'zxx',
      'English',
      'e',
      '-en',
    ]) {
      test('"$tag" is unknown, not English', () {
        final language = speechLanguageOf(tag);
        expect(language, isA<SpeechLanguageUnknown>());
        expect(speechLanguageNotice(language), contains('does not know'));
      });
    }
  });
}
