// The store of maps and words heard (follow-the-audio task 2.1): what the
// worker and the Text tab rely on, over the database and over the fake.
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../../support/map_store_support.dart';

const _tenMinutes = 600000;

typedef _Books = Future<void> Function(List<int> durations, {String? textId});

void main() {
  group('database', () {
    _contract(() {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      return (
        DriftAudioTextMapStore(
          db,
          IoHeardWordFiles(heardWordsDirectory().path),
        ),
        (durations, {textId = 'text'}) =>
            putMapBook(db, 'b', fileDurationsMs: durations, textId: textId),
      );
    });
  });
  group('fake', () {
    _contract(() {
      final fake = FakeAudioTextMapStore();
      return (
        fake,
        (durations, {textId = 'text'}) async =>
            fake.setBook('b', fileDurationsMs: durations, textId: textId),
      );
    });
  });
}

void _contract((AudioTextMapStore, _Books) Function() create) {
  late AudioTextMapStore store;
  late _Books setBook;
  late MapBasis basis;

  setUp(() async {
    final (s, b) = create();
    store = s;
    setBook = b;
    await setBook([_tenMinutes, _tenMinutes]);
    basis = (await store.basisOf('b'))!;
  });

  Future<BookMapState> state() async => (await store.status('b')).state;
  Future<BookAudioMap?> map([int textWords = 1000]) =>
      store.watchMap('b', textWords: textWords).first;
  BookAudioMap both(AudioTextMap? a, AudioTextMap? b) => BookAudioMap([a, b]);

  test('a book without text or audio has no basis and nothing begun', () async {
    await setBook([_tenMinutes], textId: null);
    expect(await store.basisOf('b'), isNull);
    expect(await store.status('b'), BookMapStatus());
    expect(await state(), BookMapState.notBegun);
    expect(await store.basisOf('nobody'), isNull);
    expect(await map(), isNull);
    await store.stop('b');
    await store.askAgain('b');
    expect(await state(), BookMapState.notBegun);
  });

  test('words are kept piece by piece and come back in order', () async {
    expect(basis.fileDurationsMs, [_tenMinutes, _tenMinutes]);
    expect(await state(), BookMapState.notBegun);
    expect(await store.keepHeard(basis, minuteOf(1, 4, 'later on')), isTrue);
    expect(await store.keepHeard(basis, minuteOf(1, 3, 'sooner')), isTrue);
    expect(await store.keepHeard(basis, minuteOf(0, 0, 'first')), isTrue);
    expect(
      [
        for (final p in await store.heard(basis))
          (p.file, p.fromMs, [for (final w in p.words) w.text].join(' ')),
      ],
      [(0, 0, 'first'), (1, 180000, 'sooner'), (1, 240000, 'later on')],
    );
    final status = await store.status('b');
    expect(status.state, BookMapState.inPart);
    expect([for (final f in status.files) f.heardMs], [60000, 120000]);
    expect((status.heardMs, status.durationMs), (180000, 2 * _tenMinutes));
  });

  test('a piece that overlaps or lies outside is a mistake', () async {
    await store.keepHeard(basis, minuteOf(0, 3));
    for (final (from, to) in [
      (180000, 240000),
      (170000, 181000),
      (239999, 250000),
      (100000, 300000),
      (590000, 600001),
      (5, 5),
      (-1, 5),
    ]) {
      await expectLater(
        () async => store.keepHeard(
          basis,
          HeardPiece(file: 0, fromMs: from, toMs: to, words: const []),
        ),
        throwsArgumentError,
        reason: '$from to $to',
      );
    }
    expect(await store.heard(basis), hasLength(1));
  });

  test(
    'a part of a map is there at once, and its words until it is done',
    () async {
      await store.keepHeard(basis, minuteOf(1, 0));
      await store.keepMap(basis, both(null, evenMap(501, 540, untilMs: 60000)));
      expect((await map())!.placeAt(1, 30000).state, MapState.read);
      expect((await map())!.files[0], isNull);
      expect(await state(), BookMapState.inPart);
      expect(await store.heard(basis), hasLength(1));

      await store.keepMap(
        basis,
        both(evenMap(1, 500), evenMap(501, 560, untilMs: 90000)),
        done: {0},
      );
      expect((await map())!.files[0]!.isComplete, isTrue);
      expect((await map())!.files[1]!.wordsOf(0), (first: 501, last: 560));
      final status = await store.status('b');
      expect([for (final f in status.files) f.isDone], [true, false]);
      expect(status.files[0].heardMs, _tenMinutes);

      await store.keepMap(basis, both(null, evenMap(501, 1000)), done: {1});
      expect(await state(), BookMapState.done);
      expect(await store.heard(basis), isEmpty);
      expect((await map())!.isComplete, isTrue);
    },
  );

  test(
    'a map that is done is not changed, and its neighbour gives way',
    () async {
      await store.keepMap(basis, both(evenMap(1, 510), null), done: {0});
      await store.keepMap(
        basis,
        both(evenMap(1, 20), evenMap(501, 1000)),
        done: {1},
      );
      final kept = (await map())!;
      expect(kept.files[0]!.wordsOf(0), (first: 1, last: 510));
      expect(kept.files[1]!.wordsOf(1), (first: 511, last: 1000));
      expect(await state(), BookMapState.done);
    },
  );

  test('done without a map, or a map of other files, is a mistake', () async {
    await expectLater(
      () async =>
          store.keepMap(basis, both(evenMap(1, 20), null), done: {0, 1}),
      throwsArgumentError,
    );
    await expectLater(
      () async => store.keepMap(basis, BookAudioMap([evenMap(1, 2)])),
      throwsArgumentError,
    );
    expect(await map(), isNull);
  });

  test('a file without a length has nothing to do', () async {
    await setBook([_tenMinutes, 0]);
    basis = (await store.basisOf('b'))!;
    expect(await state(), BookMapState.notBegun);
    await store.keepMap(basis, both(evenMap(1, 900), null), done: {0});
    expect(await state(), BookMapState.done);
  });

  test('a map for a text of another number of words is not there', () async {
    await store.keepMap(basis, both(evenMap(1, 500), null));
    expect(await map(999), isNull);
  });

  test('the Text tab hears of every part, and of nothing else', () async {
    final told = <List<bool>?>[];
    final sub = store
        .watchMap('b', textWords: 1000)
        .listen((m) => told.add(m?.files.map((f) => f != null).toList()));
    addTearDown(sub.cancel);
    Future<void> settle() => pumpEventQueue(times: 200);
    await settle();
    await store.begin(basis, 1);
    await store.keepHeard(basis, minuteOf(1, 0));
    await settle();
    expect(told, [null]);
    final part = evenMap(501, 540, untilMs: 60000);
    await store.keepMap(basis, both(null, part));
    await settle();
    await store.keepMap(basis, both(null, part));
    await store.paused(basis, 1);
    await settle();
    expect(told, [
      null,
      [false, true],
    ]);
    await store.keepMap(basis, both(evenMap(1, 500), part), done: {0});
    await settle();
    await setBook([_tenMinutes, _tenMinutes], textId: 'another');
    await settle();
    expect(told.skip(2), [
      [true, true],
      null,
    ]);
  });

  test('the progress is told minute by minute', () async {
    final told = <int>[];
    final sub = store.watchStatus('b').listen((s) => told.add(s.heardMs));
    addTearDown(sub.cancel);
    for (var m = 0; m < 3; m++) {
      await pumpEventQueue(times: 200);
      await store.keepHeard(basis, minuteOf(0, m));
    }
    await pumpEventQueue(times: 200);
    expect(told, [0, 60000, 120000, 180000]);
  });

  test('another text or other audio ends the run: nothing is kept', () async {
    await store.keepHeard(basis, minuteOf(0, 0));
    await store.keepMap(basis, both(evenMap(1, 50, untilMs: 60000), null));
    for (final change in [
      () => setBook([_tenMinutes, _tenMinutes], textId: 'another'),
      () => setBook([_tenMinutes, _tenMinutes + 1], textId: 'another'),
    ]) {
      await change();
      expect(await map(), isNull);
      expect(await store.heard(basis), isEmpty);
      expect(await store.keepHeard(basis, minuteOf(0, 1)), isFalse);
      expect(
        await store.keepMap(basis, both(evenMap(1, 50), null), done: {0}),
        isFalse,
      );
      expect(await store.begin(basis, 0), isNull);
      expect(await store.paused(basis, 0), isFalse);
      expect(await store.leaveOut(basis, 0), isFalse);
      expect(await store.refuse(basis, MapRefusal.otherText), isFalse);
      expect(await state(), BookMapState.notBegun);
      basis = (await store.basisOf('b'))!;
      expect(await store.heard(basis), isEmpty);
      await store.keepHeard(basis, minuteOf(0, 0));
    }
  });

  test('a run that was cut off is told from one that ended in order', () async {
    expect(await store.begin(basis, 0), 0);
    await store.keepHeard(basis, minuteOf(0, 0));
    await store.paused(basis, 0);
    expect(await store.begin(basis, 0), 0);
    await store.keepHeard(basis, minuteOf(0, 1));
    expect(await store.begin(basis, 0), 1, reason: 'cut off');
    await store.keepHeard(basis, minuteOf(0, 2));
    expect(await store.begin(basis, 0), 1, reason: 'cut off, but it went on');
    expect(await store.begin(basis, 0), 2, reason: 'cut off at once');
    expect(await store.begin(basis, 1), 0, reason: 'the other file');
  });

  test('a file that is left out waits for the listener', () async {
    await store.begin(basis, 0);
    await store.keepHeard(basis, minuteOf(0, 0));
    await store.leaveOut(basis, 0);
    expect(await state(), BookMapState.inPart, reason: 'one file is left');
    await store.keepMap(basis, both(null, evenMap(501, 1000)), done: {1});
    expect(await state(), BookMapState.leftOut);
    expect((await store.status('b')).files[0].isLeftOut, isTrue);
    await store.askAgain('b');
    expect(await state(), BookMapState.inPart);
    expect(await store.begin(basis, 0), 0);
    expect(await store.heard(basis), hasLength(1));
  });

  test('a refusal leaves no map and no words, until asked again or until the '
      'audio is another', () async {
    await store.keepHeard(basis, minuteOf(0, 0));
    await store.keepMap(basis, both(evenMap(1, 50, untilMs: 60000), null));
    await store.refuse(basis, MapRefusal.otherText);
    expect(await map(), isNull);
    expect(await store.heard(basis), isEmpty);
    final status = await store.status('b');
    expect(status.state, BookMapState.refused);
    expect(status.refusal, MapRefusal.otherText);
    await store.askAgain('b');
    expect(await state(), BookMapState.notBegun);

    await store.refuse(basis, MapRefusal.textMuchLonger);
    await setBook([_tenMinutes, _tenMinutes, _tenMinutes]);
    expect(await state(), BookMapState.notBegun);
  });

  test(
    'a stopped map stays usable, and a finished one is not stopped',
    () async {
      final part = evenMap(1, 50, untilMs: 60000);
      await store.keepHeard(basis, minuteOf(0, 0));
      await store.keepMap(basis, both(part, null));
      await store.stop('b');
      expect(await state(), BookMapState.stopped);
      expect((await map())!.placeAt(0, 30000).state, MapState.read);
      expect(await store.keepHeard(basis, minuteOf(0, 1)), isTrue);
      await store.askAgain('b');
      expect(await state(), BookMapState.inPart);
      await store.stop('b');
      await store.keepMap(
        basis,
        both(evenMap(1, 500), evenMap(501, 1000)),
        done: {0, 1},
      );
      expect(await state(), BookMapState.done);
    },
  );

  test('turning the feature off removes the words heard and keeps finished '
      'maps', () async {
    await store.keepHeard(basis, minuteOf(1, 0));
    await store.keepMap(
      basis,
      both(evenMap(1, 500), evenMap(501, 540, untilMs: 60000)),
      done: {0},
    );
    await store.forgetUnfinished();
    expect(await store.heard(basis), isEmpty);
    final left = (await map())!;
    expect(left.files[0], isNotNull);
    expect(left.files[1], isNull);
    expect((await store.status('b')).files[1].heardMs, 0);
  });

  test('nothing that is printed holds a word', () async {
    final piece = minuteOf(0, 0, 'secret');
    await store.keepHeard(basis, piece);
    String? message;
    try {
      await store.keepHeard(basis, piece);
    } on ArgumentError catch (e) {
      message = '$e';
    }
    for (final printed in [
      message!,
      '$basis',
      '${await store.status('b')}',
      '${await store.heard(basis)}',
      '${(await store.heard(basis)).single.words}',
    ]) {
      expect(printed, isNot(contains('secret')));
    }
  });
}
