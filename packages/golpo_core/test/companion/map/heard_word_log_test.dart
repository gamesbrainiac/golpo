// The files with the words heard (follow-the-audio task 2.3): what is cut off,
// damaged or foreign is not there, and nothing wrong ever comes out.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_core/src/companion/map/heard_word_log.dart';
import 'package:test/test.dart';

import '../../support/map_store_support.dart';

const _name = '00112233445566778899aabbccddeeff';
const _hour = 3600000;

void main() {
  late Directory dir;
  late IoHeardWordFiles files;
  late HeardWordLog log;
  late File file;

  setUp(() {
    dir = heardWordsDirectory();
    files = IoHeardWordFiles(dir.path);
    log = HeardWordLog(files);
    file = File('${dir.path}/$_name');
  });

  Future<void> add(int minute, String text) {
    final piece = minuteOf(0, minute, text);
    return log.append(_name, piece, encodeHeardPiece(piece), durationMs: _hour);
  }

  Future<List<String>> texts() async => [
    for (final p in await HeardWordLog(
      files,
    ).read(_name, file: 0, durationMs: _hour))
      '${p.fromMs ~/ 60000} ${p.words.map((w) => w.text).join(' ')}',
  ];

  /// Three minutes, the last one first.
  Future<Uint8List> three() async {
    await add(2, 'gamma');
    await add(0, 'alpha');
    await add(1, 'beta');
    return file.readAsBytesSync();
  }

  test('nothing there is nothing heard', () async {
    expect(await texts(), isEmpty);
    expect(await log.heardMs(_name, durationMs: _hour), 0);
    expect(await files.names(), isEmpty);
    expect(dir.existsSync(), isFalse);
    await files.delete(_name);
  });

  test('a file cut off anywhere has the whole pieces before it', () async {
    final whole = await three();
    expect(await texts(), ['0 alpha', '1 beta', '2 gamma']);
    final all = ['2 gamma', '0 alpha', '1 beta'];
    var most = 0;
    for (var n = 0; n <= whole.length; n++) {
      file.writeAsBytesSync(Uint8List.sublistView(whole, 0, n));
      final left = await texts();
      expect(left.toSet(), all.take(left.length).toSet(), reason: '$n');
      expect(left.length, greaterThanOrEqualTo(most));
      most = left.length;
    }
    expect(most, 3);
  });

  test('a changed byte never gives wrong words, and the file can be used '
      'again', () async {
    final whole = await three();
    for (var n = 0; n < whole.length; n++) {
      file.writeAsBytesSync(Uint8List.fromList(whole)..[n] ^= 0x10);
      expect(
        ['0 alpha', '1 beta', '2 gamma'],
        containsAll(await texts()),
        reason: 'byte $n',
      );
      expect(await texts(), hasLength(lessThan(3)), reason: 'byte $n');
      log = HeardWordLog(files);
      await add(5, 'later');
      expect(await texts(), contains('5 later'), reason: 'byte $n');
    }
  });

  test(
    'zeros after a crash, and a file of something else, are nothing',
    () async {
      final whole = await three();
      file.writeAsBytesSync([...whole, ...Uint8List(4096)]);
      expect(await texts(), hasLength(3));
      await add(3, 'delta');
      expect(await texts(), hasLength(4));
      final other = File('${dir.path}/${'f' * 32}')..writeAsBytesSync(whole);
      expect(
        await log.read('f' * 32, file: 0, durationMs: _hour),
        isEmpty,
        reason: 'the words of another audio file',
      );
      other.deleteSync();
    },
  );

  test('a piece beyond the end of the audio is not there', () async {
    await three();
    final short = await HeardWordLog(files)
        .read(_name, file: 0, durationMs: 120000);
    expect([for (final p in short) p.fromMs], [0, 60000]);
  });

  test('a piece can be taken back, unless another one followed', () async {
    Future<HeardWordAppend> append(int minute) {
      final piece = minuteOf(0, minute);
      return log.append(
        _name,
        piece,
        encodeHeardPiece(piece),
        durationMs: _hour,
      );
    }

    final first = await append(0);
    await log.takeBack(first);
    expect(file.existsSync(), isFalse);
    await append(0);
    final second = await append(1);
    final third = await append(2);
    await log.takeBack(second);
    expect(await texts(), hasLength(3));
    await log.takeBack(third);
    expect(await texts(), hasLength(2));
  });

  test('a name that leads elsewhere is refused', () async {
    for (final name in ['', '../x', 'a/b', '.', '..', r'a\b']) {
      await expectLater(
        () async => files.write(name, 0, Uint8List(1)),
        throwsArgumentError,
      );
    }
  });
}
