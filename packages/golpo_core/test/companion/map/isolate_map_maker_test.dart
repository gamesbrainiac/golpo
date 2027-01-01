// Making a map away from the main isolate, over a real cache folder (MAP-102).
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../../support/map_support.dart';

void main() {
  final novel = madeWords(4000, 1);
  final book = MapBook([
    ('One', paragraphs(novel.sublist(0, 1500))),
    ('Two', paragraphs(novel.sublist(1500))),
  ]);
  const end = 4000 * stepMs;
  late Directory dir;
  late TextCacheStore store;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('golpo_map_');
    store = TextCacheStore(const IoImportFileSystem(), dir.path);
    await store.write(book.document);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  IsolateMapMaker start({TextCacheStore? from}) {
    final maker = IsolateMapMaker(
      store: from ?? store,
      manifest: book.document.manifest,
      index: book.index,
      fileDurationsMs: const [end],
    );
    addTearDown(maker.close);
    return maker;
  }

  HeardPiece words(int from, int to) => HeardPiece(
    file: 0,
    fromMs: from * stepMs,
    toMs: to * stepMs,
    words: spoken(novel.sublist(from, to), fromMs: from * stepMs),
  );

  Matcher problem(MapWorkProblem problem) => throwsA(
    isA<MapWorkException>().having((e) => e.problem, 'problem', problem),
  );

  test('gives what the maker on the spot gives, piece by piece', () async {
    final maker = start();
    final here = MapMaker(text: book.text, fileDurationsMs: const [end]);
    for (final piece in [
      words(2000, 3000),
      words(3000, 4000),
      words(0, 2000),
    ]) {
      here.add(piece);
      final there = await maker.add([piece], nearWord: 1500);
      expect(
        encodeAudioTextMap((there as MapFits).map.files.single!),
        encodeAudioTextMap((here.result() as MapFits).map.files.single!),
      );
      expect(there.foundWords, here.result().foundWords);
    }
  });

  test('takes up the words of an earlier run in one call', () async {
    final result = await start().add([
      words(0, 100),
      words(300, 900),
      words(100, 300),
    ]);
    expect(result, isA<MapFits>());
    expect(result.foundWords, 900);
  });

  test('answers in order without waiting for each', () async {
    final maker = start();
    final results = await Future.wait([
      maker.add(const []),
      maker.add([words(0, 500)]),
      maker.add([words(500, 4000)]),
    ]);
    expect(results.map((r) => r.heardWords), [0, 500, 4000]);
  });

  test('a bad piece is named, and the work goes on', () async {
    final maker = start();
    await maker.add([words(0, 500)]);
    await expectLater(
      maker.add([words(400, 600)]),
      problem(MapWorkProblem.badPiece),
    );
    expect((await maker.add([words(500, 600)])).heardWords, 600);
  });

  test('ends at once when it is closed', () async {
    final maker = start();
    final waiting = maker.add([words(0, 4000)]);
    maker.close();
    await expectLater(waiting, problem(MapWorkProblem.closed));
    await expectLater(maker.add(const []), problem(MapWorkProblem.closed));

    final busy = start();
    await busy.add(const []);
    final answer = busy.add([words(0, 4000)]);
    busy.close();
    await expectLater(answer, problem(MapWorkProblem.closed));
  });

  test('a text that cannot be read is named', () async {
    final empty = Directory('${dir.path}/empty')..createSync();
    final maker = start(
      from: TextCacheStore(const IoImportFileSystem(), empty.path),
    );
    await expectLater(
      maker.add([words(0, 500)]),
      problem(MapWorkProblem.textUnreadable),
    );
    await expectLater(
      maker.add(const []),
      problem(MapWorkProblem.textUnreadable),
    );
  });

  test('a text that is not the one that was counted is refused', () {
    final other = MapBook([
      ('One', paragraphs(novel.sublist(0, 1400))),
      ('Two', paragraphs(novel.sublist(1400))),
    ]);
    expect(
      () => MapText.of(book.document, other.index),
      throwsA(isA<MapTextException>()),
    );
    expect(
      () => MapTextBuilder(book.index).finish(),
      throwsA(isA<MapTextException>()),
    );
  });
}
