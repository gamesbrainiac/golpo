// The library without speech data: what it exports, and that bad input gives a typed failure. Skips where there is no library.
@Timeout(Duration(seconds: 60))
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_speech/golpo_speech.dart';
import 'package:golpo_speech/src/bindings.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support/speech.dart';

void main() {
  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('golpo-speech-');
    addTearDown(() => folder.deleteSync(recursive: true));
  });
  String write(String name, List<int> bytes) {
    final file = File(p.join(folder.path, name))..writeAsBytesSync(bytes);
    return file.path;
  }

  Future<void> expectFailure(
    String recogniser,
    String voice,
    HearingFailureKind kind,
  ) => expectLater(
    const NativeWordRecogniser().open(
      SpeechDataFiles(recogniser: recogniser, voiceDetector: voice),
    ),
    throwsA(
      isA<HearingFailure>()
          .having((e) => e.kind, 'kind', kind)
          .having((e) => '$e', 'text', 'HearingFailure(${kind.name})'),
    ),
  );

  test('a device without the library says so', () async {
    await expectFailure('a', 'b', HearingFailureKind.unsupported);
  }, skip: noLibrary == null ? 'the library is there' : false);

  group('the library', () {
    test('has the version of the header', () {
      final header = _packageFile('native/golpo_speech.h').readAsStringSync();
      expect(speechVersion(), speechApiVersion);
      expect(
        header,
        contains('#define GOLPO_SPEECH_API_VERSION $speechApiVersion\n'),
      );
    });

    test('files that are not there', () async {
      await expectFailure(
        p.join(folder.path, 'no.tzf'),
        p.join(folder.path, 'no.onnx'),
        HearingFailureKind.dataMissing,
      );
      await expectFailure(
        folder.path,
        folder.path,
        HearingFailureKind.dataMissing,
      );
    });

    test('files that are something else', () async {
      final random = Random(7);
      for (final bytes in [
        <int>[],
        [1, 2, 3],
        'TZF7'.codeUnits,
        [...'TZF7'.codeUnits, ...List.filled(64, 255)],
        List.generate(100000, (_) => random.nextInt(256)),
      ]) {
        final file = write('bad', bytes);
        await expectFailure(file, file, HearingFailureKind.dataUnusable);
      }
    });

    test('null pointers give a code and no crash', () {
      using((arena) {
        final speech = arena<Pointer<Speech>>();
        final recording = arena<Pointer<SpeechRecording>>();
        final name = 'en'.toNativeUtf8(allocator: arena);
        final words = arena<Pointer<SpeechWord>>();
        final count = arena<Size>();
        final sound = arena<Float>(4);
        expect(speechOpen(nullptr, name, 1, speech), -1);
        expect(speechOpen(name, nullptr, 1, speech), -1);
        expect(speechOpen(name, name, 1, nullptr), -1);
        expect(speechSetThreads(nullptr, 1), -1);
        expect(speechStart(nullptr, name, recording), -1);
        expect(speechPush(nullptr, sound, 4), -1);
        expect(speechFinish(nullptr), -1);
        expect(speechNext(nullptr, words, count), -1);
        expect(speechPosition(nullptr, nullptr), -1);
        expect(speechEnd(nullptr), 0);
        expect(speechClose(nullptr), 0);
      });
    });
  }, skip: noLibrary ?? false);

  test('the C interface limits and refuses', () {
    using((arena) {
      final speech = arena<Pointer<Speech>>();
      final recording = arena<Pointer<SpeechRecording>>();
      final en = 'en'.toNativeUtf8(allocator: arena);
      expect(
        speechOpen(
          speechData.recogniser.toNativeUtf8(allocator: arena),
          speechData.voiceDetector.toNativeUtf8(allocator: arena),
          0,
          speech,
        ),
        0,
      );
      expect(speechStart(speech.value, nullptr, recording), -1);
      final latin = arena<Uint8>(2)..[0] = 0xff;
      expect(speechStart(speech.value, latin.cast(), recording), -1);
      expect(speechStart(speech.value, en, recording), 0);
      expect(speechSetThreads(speech.value, 2), -5);
      // Closing first is harmless.
      expect(speechClose(speech.value), 0);
      const most = 4800000;
      final silence = arena<Float>(most + 1);
      expect(speechPush(recording.value, silence, most + 1), -6);
      expect(speechPush(recording.value, silence, most), 0);
      expect(speechPush(recording.value, silence, 1), -6);
      final words = arena<Pointer<SpeechWord>>();
      final count = arena<Size>();
      while (speechNext(recording.value, words, count) == 1) {}
      expect(speechPush(recording.value, silence, 1), 0);
      expect(speechPush(recording.value, nullptr, 1), -1);
      expect(speechFinish(recording.value), 0);
      expect(speechPush(recording.value, silence, 1), -1);
      while (speechNext(recording.value, words, count) == 1) {}
      final heard = arena<Int64>();
      expect(speechPosition(recording.value, heard), 0);
      expect(heard.value, closeTo(300000, 100));
      expect(speechEnd(recording.value), 0);
    });
  }, skip: noSpeechData ?? false);

  test('exports the functions of the header and nothing else', () {
    final result = Process.runSync('bash', [
      _packageFile('tool/check_exports.sh').path,
      _builtLibrary()!.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  }, skip: noLibrary ?? (_builtLibrary() == null ? 'not found' : false));
}

/// [path] in this package, whether the tests run there or at the root.
File _packageFile(String path) => File(path).existsSync()
    ? File(path)
    : File(p.join('packages/golpo_speech', path));

/// The library that was built for this computer, the newest one.
File? _builtLibrary() {
  final name = Platform.isMacOS
      ? 'libgolpo_speech.dylib'
      : 'libgolpo_speech.so';
  const builds = '.dart_tool/hooks_runner/shared/golpo_speech/build';
  final found = [
    for (final root in ['../..', '.'])
      if (Directory(p.join(root, builds)) case final folder
          when folder.existsSync())
        for (final build in folder.listSync())
          if (File(p.join(build.path, name)) case final file
              when file.existsSync())
            file,
  ]..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  return found.firstOrNull;
}
