// The search away from the main isolate, over a real cache folder (LOC-503).
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../../support/listening_support.dart';

void main() {
  late ListeningBook book;
  late Directory dir;
  late TextCacheStore store;
  late TextManifest manifest;

  setUpAll(() async {
    book = await beaconBook();
    dir = Directory.systemTemp.createTempSync('golpo_listen_');
    store = TextCacheStore(const IoImportFileSystem(), dir.path);
    final document = TextDocument(converterVersion: 1, chapters: book.chapters);
    await store.write(document);
    manifest = document.manifest;
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  ListeningTextSearch search() => isolateListeningSearch(
    store: store,
    manifest: manifest,
    index: book.index,
  );
  final never = Completer<void>().future;

  int longest() {
    var best = 0;
    for (var c = 0; c < book.words.length; c++) {
      if (book.words[c].length > book.words[best].length) best = c;
    }
    return best;
  }

  HeardWindow window() => windowOf(
    book.words[longest()].sublist(300, 335),
    startMs: 300 * msPerWord,
  );

  test('finds what the search on the spot finds', () async {
    final c = longest();
    final result = await search()(window(), book.estimateFor(c), never);
    expect(result, isA<ListeningFound>());
    result as ListeningFound;
    expect((result.chapter, result.wordOffset), (c, 335));
    expect(result.audioMs, 335 * msPerWord);
    expect(result.correctionWordFor(book.estimateFor(c)), 335);
  });

  test('works with a whole-book estimate and with none', () async {
    for (final estimate in [book.wholeBookEstimate(), null]) {
      final result = await search()(window(), estimate, never);
      expect(result, isA<ListeningFound>());
    }
  });

  test('ends at once when nobody wants the answer any more', () async {
    final cancel = Completer<void>();
    final answer = search()(window(), null, cancel.future);
    cancel.complete();
    expect(
      await answer,
      isA<ListeningNothing>().having(
        (r) => r.reason,
        'reason',
        ListeningNothingReason.cancelled,
      ),
    );
  });

  test('a damaged chapter file is no place, not an error', () async {
    final broken = Directory('${dir.path}/broken')..createSync();
    final result = await isolateListeningSearch(
      store: TextCacheStore(const IoImportFileSystem(), broken.path),
      manifest: manifest,
      index: book.index,
    )(window(), book.estimateFor(longest()), never);
    expect(
      result,
      isA<ListeningNothing>().having(
        (r) => r.reason,
        'reason',
        ListeningNothingReason.textUnreadable,
      ),
    );
  });
}
