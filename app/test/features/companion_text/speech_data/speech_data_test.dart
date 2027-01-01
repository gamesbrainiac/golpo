@Tags(['security'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_transfer_policy.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

import '../../../support/range_file_server.dart';
import '../../../support/speech_data_harness.dart';

const _finished = {'en-1/words', 'en-1/voice'};

/// Cannot read any file, or cannot even begin to.
final class _Verifier implements FileVerifier {
  const _Verifier() : _throws = false;
  const _Verifier.throwing() : _throws = true;

  final bool _throws;

  @override
  Future<VerifyOutcome> check(VerifyJob job, {Future<void>? stop}) async =>
      _throws ? throw StateError('no isolate') : VerifyOutcome.unreadable;
}

void main() {
  late SpeechDataRig rig;
  setUp(() async => rig = await speechDataRig());

  Matcher failed(SpeechDataFailure reason) =>
      isA<SpeechDataFailed>().having((s) => s.reason, 'reason', reason);

  /// Downloads the right files.
  Future<SpeechData> ready() async {
    final data = await rig.open();
    await data.agree();
    expect(await speechDataEnds(data), isA<SpeechDataReady>());
    return data;
  }

  test('nothing is requested before the yes, and nothing after a no', () async {
    final data = await rig.open();
    expect(data.state, isA<SpeechDataMissing>());
    expect(data.ask(), isTrue);
    expect(data.state, isA<SpeechDataAsking>());
    expect(data.ask(), isFalse, reason: 'it is being asked');
    await data.decline();
    expect(data.state, isA<SpeechDataMissing>());
    await pumpEventQueue();
    expect(rig.headers, isEmpty);
    expect(rig.onDisk, isEmpty);
  });

  test('a yes downloads, checks, unpacks and keeps both files', () async {
    final data = await rig.open();
    final seen = <SpeechDataState>[];
    data.states.listen(seen.add);
    await data.agree();
    final end = await speechDataEnds(data) as SpeechDataReady;

    expect(rig.onDisk, _finished);
    final paths = (await data.checkedPaths())!;
    expect(File(paths.recogniser).readAsBytesSync(), rig.words);
    expect(File(paths.voiceDetector).readAsBytesSync(), rig.voice);
    expect(end.bytes, rig.words.length + rig.voice.length);

    final loading = seen.whereType<SpeechDataLoading>().toList();
    expect(loading.first.doneBytes, 0);
    expect(loading.last.fraction, 1);
    expect(loading.any((s) => s.preparing), isTrue);
    for (var i = 1; i < loading.length; i++) {
      expect(
        loading[i].doneBytes,
        greaterThanOrEqualTo(loading[i - 1].doneBytes),
      );
    }
    // There after a restart, without another request.
    final requests = rig.headers.length;
    expect((await rig.open()).state, isA<SpeechDataReady>());
    expect(rig.headers, hasLength(requests));
  });

  test('the requests tell nothing, and no cookie is sent on', () async {
    await ready();
    expect(rig.asked.map((url) => url.host), [
      speechDataHost,
      speechDataFileHost,
      speechDataHost,
      speechDataFileHost,
    ]);
    for (final headers in rig.headers) {
      expect(headers.keys.toSet(), {'host', 'accept-encoding'});
      expect(headers['accept-encoding'], 'identity');
    }
  });

  group('a file that is not the expected one is deleted unopened', () {
    Future<void> isRefused(SpeechData data) async {
      await data.agree();
      expect(await speechDataEnds(data), failed(SpeechDataFailure.changed));
      expect(rig.onDisk, isEmpty);
    }

    test('other bytes of the same size; the next try can work', () async {
      final wrong = Uint8List.fromList(rig.servedWords.bytes);
      wrong[wrong.length ~/ 2] ^= 1;
      rig.files.files[SpeechDataRig.wordsName] = ServedFile(wrong);
      final data = await rig.open();
      await isRefused(data);
      // Not tried again by itself after a restart.
      expect((await rig.open()).state, isA<SpeechDataMissing>());

      rig.serve();
      await data.agree();
      expect(await speechDataEnds(data), isA<SpeechDataReady>());
    });

    test('more bytes than expected', () async {
      rig.files.files[SpeechDataRig.wordsName] = ServedFile(
        Uint8List.fromList([...rig.servedWords.bytes, 0]),
      );
      await isRefused(await rig.open());
    });

    test('the right download that unpacks to something else', () async {
      await isRefused(await rig.open(rig.packWith(wordsSha256: '0' * 64)));
    });

    test('the right download that unpacks to more than expected', () async {
      await isRefused(await rig.open(rig.packWith(wordsBytes: 1000)));
    });
  });

  test('fewer bytes than expected never become speech data', () async {
    rig.files.files[SpeechDataRig.wordsName] = ServedFile(
      Uint8List.sublistView(rig.servedWords.bytes, 0, 1000),
    );
    final data = await rig.open();
    await data.agree();
    expect(await speechDataEnds(data), isA<SpeechDataFailed>());
    expect(rig.onDisk.intersection(_finished), isEmpty);
  });

  group('unpacking', () {
    late String from;
    late String to;
    setUp(() {
      from = p.join(rig.root.path, 'packed');
      to = p.join(rig.root.path, 'unpacked');
    });

    test('stops at the limit and writes no byte past it', () async {
      // 20 MB of zeros in about 20 KB.
      File(from).writeAsBytesSync(gzip.encode(Uint8List(20000000)));
      expect(
        await unpackSpeechData(from: from, to: to, maxBytes: 100000),
        isFalse,
      );
      expect(File(to).lengthSync(), lessThanOrEqualTo(100000));
    });

    test('refuses what is not packed', () async {
      File(from).writeAsBytesSync(rig.voice);
      expect(
        await unpackSpeechData(from: from, to: to, maxBytes: 100000),
        isFalse,
      );
    });
  });

  group('a break', () {
    test('the app ends: the next start goes on, from the same byte', () async {
      const half = 30000;
      rig.servedWords.holdAfter = half;
      final data = await rig.open();
      await data.agree();
      await data.states.firstWhere(
        (s) => s is SpeechDataLoading && s.doneBytes == half,
      );
      await data.dispose();
      expect(rig.onDisk, contains('en-1.part/words.gz.part'));
      expect(rig.onDisk.intersection(_finished), isEmpty);
      rig.servedWords.release();

      expect(await speechDataEnds(await rig.open()), isA<SpeechDataReady>());
      expect(rig.files.requests.map((r) => r.range), [
        null,
        'bytes=$half-',
        null,
      ]);
    });

    test('a crash while unpacking: what is half done is not trusted', () async {
      rig.file('en-1.part/agreed').createSync(recursive: true);
      rig.file('en-1.part/words').writeAsBytesSync(Uint8List(rig.words.length));
      rig.file('en-1.part/words.new').writeAsBytesSync(Uint8List(10));
      final data = await rig.open();
      expect(await speechDataEnds(data), isA<SpeechDataReady>());
      final paths = (await data.checkedPaths())!;
      expect(File(paths.recogniser).readAsBytesSync(), rig.words);
      expect(rig.onDisk, _finished);
    });

    test('a directory with a file missing or too short is not ready', () async {
      rig.file('en-1/words').createSync(recursive: true);
      rig.file('en-1/words').writeAsBytesSync(Uint8List(10));
      rig.file('en-1/voice').writeAsBytesSync(rig.voice);
      expect((await rig.open()).state, isA<SpeechDataMissing>());
      expect(rig.onDisk, isEmpty);
    });

    test('the data of another version goes, other languages stay', () async {
      rig.file('en-0/words').createSync(recursive: true);
      rig.file('xx-1/words').createSync(recursive: true);
      await ready();
      expect((await rig.open()).state, isA<SpeechDataReady>());
      expect(rig.onDisk, {..._finished, 'xx-1/words'});
    });

    test('a connection that keeps failing: failed, and a new start goes on by '
        'itself', () async {
      rig.servedWords
        ..refuseWith = HttpStatus.ok
        ..refusals = 1000;
      final data = await rig.open();
      await data.agree();
      expect(await speechDataEnds(data), failed(SpeechDataFailure.network));
      rig.serve();
      expect(await speechDataEnds(await rig.open()), isA<SpeechDataReady>());
    });
  });

  test('a cancel deletes what has arrived, for good', () async {
    rig.servedWords.holdAfter = 30000;
    final data = await rig.open();
    await data.agree();
    await rig.files.holding(SpeechDataRig.wordsName);
    await data.cancel();
    expect(data.state, isA<SpeechDataMissing>());
    expect(rig.onDisk, isEmpty);
    expect((await rig.open()).state, isA<SpeechDataMissing>());
    // And it can be had after all.
    rig.servedWords.release();
    await data.agree();
    expect(await speechDataEnds(data), isA<SpeechDataReady>());
  });

  test('removing deletes the data; a cancel does not', () async {
    final data = await ready();
    await data.cancel();
    expect(data.state, isA<SpeechDataReady>());
    await data.remove();
    expect(data.state, isA<SpeechDataMissing>());
    expect(rig.onDisk, isEmpty);
    expect((await rig.open()).state, isA<SpeechDataMissing>());
  });

  /// Breaks a download off after 30000 bytes, as the end of the app does.
  Future<void> brokenOff() async {
    rig.servedWords.holdAfter = 30000;
    final data = await rig.open();
    await data.agree();
    await data.states.firstWhere(
      (s) => s is SpeechDataLoading && s.doneBytes == 30000,
    );
    await data.dispose();
    rig.servedWords.release();
  }

  group('a no ends an earlier yes', () {
    test('after a lost connection, and a restart asks nothing and loads '
        'nothing', () async {
      await brokenOff();
      rig.servedWords
        ..refuseWith = HttpStatus.ok
        ..refusals = 1000;
      final data = await rig.open();
      expect(await speechDataEnds(data), failed(SpeechDataFailure.network));
      expect(rig.onDisk, isNotEmpty);
      expect(data.ask(), isTrue);
      await data.decline();
      expect(data.state, isA<SpeechDataMissing>());
      expect(rig.onDisk, isEmpty);

      rig.serve();
      final requests = rig.headers.length;
      final next = await rig.open();
      await pumpEventQueue();
      expect(next.state, isA<SpeechDataMissing>());
      expect(rig.headers, hasLength(requests));
    });

    test('also when a new try was just beginning', () async {
      rig.files.files.clear();
      final data = await rig.open();
      await data.agree();
      await speechDataEnds(data);
      rig.serve();
      final again = data.agree();
      expect(data.ask(), isTrue);
      await again;
      await data.decline();
      expect(data.state, isA<SpeechDataMissing>());
      expect(rig.onDisk, isEmpty);
    });

    test('a yes right after it counts', () async {
      final data = await rig.open();
      data.ask();
      final no = data.decline();
      data.ask();
      await data.agree();
      await no;
      expect(await speechDataEnds(data), isA<SpeechDataReady>());
    });
  });

  for (final (what, act) in <(String, Future<void> Function(SpeechData))>[
    ('cancel', (data) => data.cancel()),
    ('remove', (data) => data.remove()),
  ]) {
    test('$what: when the yes cannot be deleted, it does not say that all is '
        'gone', () async {
      rig.servedWords.holdAfter = 30000;
      final data = await rig.open();
      await data.agree();
      await rig.files.holding(SpeechDataRig.wordsName);
      // A directory in its place: deleting the file fails.
      final agreed = rig.file('en-1.part/agreed')..deleteSync();
      Directory(agreed.path).createSync();
      await act(data);
      expect(data.state, failed(SpeechDataFailure.notDeleted));
      expect(rig.onDisk, contains('en-1.part/words.gz.part'));

      Directory(agreed.path).deleteSync();
      await data.remove();
      expect(data.state, isA<SpeechDataMissing>());
      expect(rig.onDisk, isEmpty);
    });
  }

  group('the files are checked before they are opened', () {
    test('none without speech data', () async {
      expect(await (await rig.open()).checkedPaths(), isNull);
    });

    test('a changed file of the right size is deleted, and can be had '
        'again', () async {
      await ready();
      rig.file('en-1/voice').writeAsBytesSync(Uint8List(rig.voice.length));
      final data = await rig.open();
      expect(data.state, isA<SpeechDataReady>());
      expect(await data.checkedPaths(), isNull);
      expect(data.state, failed(SpeechDataFailure.damaged));
      expect(rig.onDisk, isEmpty);
      await data.agree();
      expect(await speechDataEnds(data), isA<SpeechDataReady>());
      expect(await data.checkedPaths(), isNotNull);
    });

    test('a check that cannot run: failed, and removing still works', () async {
      await ready();
      final data = await rig.open(null, const _Verifier.throwing());
      expect(await data.checkedPaths(), isNull);
      expect(data.state, failed(SpeechDataFailure.device));
      expect(rig.onDisk, _finished, reason: 'nothing says they are wrong');
      await data.remove();
      expect(data.state, isA<SpeechDataMissing>());
      expect(rig.onDisk, isEmpty);
    });

    test('files that cannot be read, then a no: they are gone too', () async {
      await ready();
      final data = await rig.open(null, const _Verifier());
      expect(await data.checkedPaths(), isNull);
      expect(data.state, failed(SpeechDataFailure.device));
      expect(data.ask(), isTrue);
      await data.decline();
      expect(data.state, isA<SpeechDataMissing>());
      expect(rig.onDisk, isEmpty);
      expect((await rig.open()).state, isA<SpeechDataMissing>());
    });

    test('once per start', () async {
      await ready();
      final data = await rig.open();
      final paths = await data.checkedPaths();
      expect(paths, isNotNull);
      rig.file('en-1/voice').writeAsBytesSync(Uint8List(rig.voice.length));
      expect(await data.checkedPaths(), isNotNull);
      expect(await (await rig.open()).checkedPaths(), isNull);
    });
  });

  group('what has arrived is kept', () {
    for (final (what, reason, trouble)
        in <(String, SpeechDataFailure, void Function(SpeechDataRig))>[
          (
            'when the network leads to a private address',
            SpeechDataFailure.unsafe,
            (rig) => rig.unsafe = true,
          ),
          (
            'while the server has lasting trouble',
            SpeechDataFailure.source,
            (rig) => rig.servedWords
              ..refuseWith = HttpStatus.serviceUnavailable
              ..refusals = 1000,
          ),
        ]) {
      test(what, () async {
        await brokenOff();
        trouble(rig);
        final data = await rig.open();
        expect(await speechDataEnds(data), failed(reason));
        expect(rig.file('en-1.part/words.gz.part').lengthSync(), 30000);
        rig
          ..unsafe = false
          ..serve();
        expect(await speechDataEnds(await rig.open()), isA<SpeechDataReady>());
        expect(rig.files.requests.last.status, HttpStatus.ok);
        expect(
          rig.files.requests.where((r) => r.status == 206).single.range,
          'bytes=30000-',
        );
      });
    }
  });

  group('"Download over Wi-Fi only"', () {
    test('waits on mobile data, and begins with Wi-Fi', () async {
      rig.network.kind = NetworkKind.cellular;
      final data = await rig.open();
      await data.agree();
      final waiting = await speechDataComesTo<SpeechDataWaiting>(data);
      expect(waiting.forWifi, isTrue);
      await pumpEventQueue();
      expect(rig.headers, isEmpty);
      rig.network.kind = NetworkKind.wifi;
      expect(await speechDataEnds(data), isA<SpeechDataReady>());
    });

    test('switched off while it waits: begins on mobile data', () async {
      rig.network.kind = NetworkKind.metered;
      final data = await rig.open();
      await data.agree();
      await speechDataComesTo<SpeechDataWaiting>(data);
      await rig.settings.setWifiOnly(false);
      expect(await speechDataEnds(data), isA<SpeechDataReady>());
    });

    test('Wi-Fi goes away in the middle: stops, and goes on later', () async {
      rig.servedWords.holdAfter = 30000;
      final data = await rig.open();
      await data.agree();
      await data.states.firstWhere(
        (s) => s is SpeechDataLoading && s.doneBytes == 30000,
      );
      rig.network.kind = NetworkKind.cellular;
      await speechDataComesTo<SpeechDataWaiting>(data);
      rig.servedWords.release();
      rig.network.kind = NetworkKind.wifi;
      expect(await speechDataEnds(data), isA<SpeechDataReady>());
      expect(rig.files.requests[1].range, 'bytes=30000-');
    });

    test('offline it waits for a connection; a cancel ends that', () async {
      rig.network.kind = NetworkKind.offline;
      final data = await rig.open();
      await data.agree();
      final waiting = await speechDataComesTo<SpeechDataWaiting>(data);
      expect(waiting.forWifi, isFalse);
      await data.cancel();
      expect(data.state, isA<SpeechDataMissing>());
      expect(rig.headers, isEmpty);
    });
  });

  group('a full disk', () {
    test('too little free space: nothing is requested', () async {
      rig.freeBytes = 1000;
      final data = await rig.open();
      await data.agree();
      expect(await speechDataEnds(data), failed(SpeechDataFailure.storageFull));
      expect(rig.headers, isEmpty);
    });

    test('full in the middle: no speech data', () async {
      rig.disk.left = 20000;
      final data = await rig.open();
      await data.agree();
      expect(await speechDataEnds(data), failed(SpeechDataFailure.storageFull));
      expect(rig.onDisk.intersection(_finished), isEmpty);
      expect((await rig.open()).state, isA<SpeechDataMissing>());
      expect(rig.onDisk, isEmpty);
    });
  });

  group('where the server leads', () {
    for (final (what, target) in [
      ('an unencrypted address', 'http://files.example.net/words.gz'),
      ('an address without a name', 'https://10.0.0.1/words.gz'),
      ('this device', 'https://localhost/words.gz'),
      ('credentials', 'https://you:secret@files.example.net/words.gz'),
      ('another port', 'https://files.example.net:8443/words.gz'),
    ]) {
      test('$what is refused, not asked', () async {
        rig.redirectTo = target;
        final data = await rig.open();
        await data.agree();
        expect(await speechDataEnds(data), failed(SpeechDataFailure.unsafe));
        expect(rig.asked.map((url) => url.host), [speechDataHost]);
      });
    }

    test('a file that is gone', () async {
      rig.files.files.clear();
      final data = await rig.open();
      await data.agree();
      expect(await speechDataEnds(data), failed(SpeechDataFailure.source));
    });

    test('the first address must be the one of the table', () async {
      final decision = await const SpeechDataTransferPolicy().check(
        TransferRequest(
          entryId: 'e',
          ordinal: 0,
          url: Uri.parse('https://example.org/x'),
          partFile: '',
          expectedBytes: 1,
          allowlist: DomainAllowlist.parse([speechDataHost]),
        ),
        Uri.parse('https://example.org/x'),
        hop: 0,
      );
      expect(decision, isA<ConnectionRefused>());
    });
  });
}
