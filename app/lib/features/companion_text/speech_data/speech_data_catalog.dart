/// Which speech data there is (task 1.3 of follow-the-audio; design D2): the
/// files of each language with their sizes and SHA-256, fixed in the app.
/// Nothing that differs from this table is ever used.
library;

import 'package:flutter/foundation.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

/// Directory under the storage root that holds all speech data. The device's
/// own backups leave it out (`backup_exclusion.dart`): it can be got again.
const speechDataDirectoryName = 'SpeechData';

/// Who hands the speech data out, as the listener reads it.
const speechDataSourceName = 'Hugging Face';

/// The host that is asked. It sends on to a file server of its own.
const speechDataHost = 'huggingface.co';

/// The state of the model repository all files come from.
const _revision = '688bb321efd4609a4ff1378647faba0a6ce4e48e';

const _base =
    'https://$speechDataHost/TelegramMessenger/TinyASR/resolve/$_revision/'
    'models';

/// One file, packed (gzip) as it is downloaded and unpacked as it is used.
@immutable
final class SpeechDataFile {
  const SpeechDataFile({
    required this.name,
    required this.url,
    required this.packedBytes,
    required this.packedSha256,
    required this.bytes,
    required this.sha256,
  });

  /// Its name on the device, unpacked.
  final String name;

  final String url;
  final int packedBytes;
  final String packedSha256;
  final int bytes;
  final String sha256;
}

/// The speech data of one language.
@immutable
final class SpeechDataPack {
  const SpeechDataPack({
    required this.language,
    required this.codes,
    required this.version,
    required this.recogniser,
    required this.voiceDetector,
  });

  /// The primary language subtag, and the key of the pack.
  final String language;

  /// The primary subtags that mean this language ([language] among them).
  final Set<String> codes;

  /// Part of the directory's name: data of another version is not this data.
  final String version;

  final SpeechDataFile recogniser;
  final SpeechDataFile voiceDetector;

  List<SpeechDataFile> get files => [recogniser, voiceDetector];

  /// What is downloaded.
  int get downloadBytes => files.fold(0, (sum, file) => sum + file.packedBytes);

  /// What it takes up on the device afterwards.
  int get installedBytes => files.fold(0, (sum, file) => sum + file.bytes);

  /// The name of the directory that holds the finished files.
  String get directoryName => '$language-$version';
}

/// Every language with speech data.
const speechDataPacks = <SpeechDataPack>[
  SpeechDataPack(
    language: 'en',
    codes: {'en', 'eng'},
    version: '688bb321',
    recogniser: SpeechDataFile(
      name: 'en-ru-uk.tzf',
      url: '$_base/en-ru-uk.tzf.gz',
      packedBytes: 33400935,
      packedSha256:
          '5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53',
      bytes: 38257705,
      sha256:
          '78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69',
    ),
    voiceDetector: SpeechDataFile(
      name: 'silero_vad.onnx',
      url: '$_base/silero_vad.onnx.gz',
      packedBytes: 1936861,
      packedSha256:
          '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13',
      bytes: 2204103,
      sha256:
          'f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31',
    ),
  ),
];

/// The paths of finished speech data, for the recogniser. Never log or show
/// them.
@immutable
final class SpeechDataPaths {
  SpeechDataPaths(SpeechDataPack pack, String directory)
    : recogniser = p.join(directory, pack.recogniser.name),
      voiceDetector = p.join(directory, pack.voiceDetector.name);

  final String recogniser;
  final String voiceDetector;
}

/// What Golpo can do for a text in some language.
sealed class SpeechLanguage {
  const SpeechLanguage();
}

/// There is speech data: [pack].
final class SpeechLanguageKnown extends SpeechLanguage {
  const SpeechLanguageKnown(this.pack);

  final SpeechDataPack pack;
}

/// The text says its language, and there is no speech data for it.
final class SpeechLanguageWithoutData extends SpeechLanguage {
  const SpeechLanguageWithoutData(this.name);

  /// Its English name, or null when Golpo has none for it.
  final String? name;
}

/// The text does not say its language, or not in a way Golpo can read.
final class SpeechLanguageUnknown extends SpeechLanguage {
  const SpeechLanguageUnknown();
}

/// A language tag's first part, and only the characters a tag can have.
final _tag = RegExp(r'^([a-z]{2,3})(?:[-_][a-z0-9]{1,8})*$');

/// Codes that name no language: undetermined, several, none, not coded.
const _noLanguage = {'und', 'mul', 'zxx', 'mis'};

/// What the language [tag] of a text means for speech data. Only its first
/// part counts ("en-GB", "en_US" and "EN" are English); a missing tag, one
/// that names no language and one that cannot be read are unknown, never
/// taken for English.
SpeechLanguage speechLanguageOf(
  String? tag, {
  List<SpeechDataPack> packs = speechDataPacks,
}) {
  final code = _tag.firstMatch(tag?.trim().toLowerCase() ?? '')?.group(1);
  if (code == null || _noLanguage.contains(code)) {
    return const SpeechLanguageUnknown();
  }
  for (final pack in packs) {
    if (pack.codes.contains(code)) return SpeechLanguageKnown(pack);
  }
  return SpeechLanguageWithoutData(SearchStrings.languageName(code));
}
