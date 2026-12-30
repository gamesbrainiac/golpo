// Drift shares one stream between live queries with the same text and
// variables, whatever tables they read. Two that only wait for changes and
// have the same text break each other: the second hears nothing of its own.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  test('the estimate hears of a found place while the details of a book are '
      'watched', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DriftLibraryRepository(db);
    final id = (await repo.createBook(const NewBook(title: 'Tape'))).id;

    var details = 0;
    var estimates = 0;
    final a = repo.watchMetadata(id).listen((_) => details++);
    addTearDown(a.cancel);
    await pumpEventQueue();
    final b = ChapterEstimateSource(db)
        .watch(
          bookId: id,
          audioChapter: 0,
          index: null,
          origin: AudioChapterOrigin.metadata,
          durationMs: 1000,
          textChapter: null,
        )
        .listen((_) => estimates++);
    addTearDown(b.cancel);
    await pumpEventQueue();
    expect((details, estimates), (1, 1));

    await db
        .into(db.textHeardPoints)
        .insert(
          TextHeardPointsCompanion.insert(
            bookId: id,
            audioChapterId: '0',
            audioMs: 10,
            textBlock: 0,
            wordOffset: 1,
            createdAt: DateTime(2026),
          ),
        );
    await pumpEventQueue();
    expect((details, estimates), (1, 2));

    await repo.fillMissingDetails(
      id,
      details: const BookDetailValues(publisher: 'House'),
      source: const DetailSource.file(),
    );
    await pumpEventQueue();
    expect((details, estimates), (2, 2));
  });

  test('no live query has the text of another', () async {
    // Absolute: the working directory belongs to the whole process, and a test
    // running beside this one may change it.
    final library = await Isolate.resolvePackageUri(
      Uri.parse('package:golpo_core/golpo_core.dart'),
    );
    final core = File.fromUri(library!).parent;
    final packages = core.parent.parent;
    final texts = <String, String>{};
    final live = RegExp(
      r'''customSelect\(\s*(?://[^\n]*\s*)*((?:'[^'\n]*'|"[^"\n]*")\s*)+,?[^;]*?\)\s*\.watch\w*\(''',
    );
    for (final root in [
      core.path,
      '${packages.path}/golpo_plugin_host/lib',
      '${packages.parent.path}/app/lib',
    ]) {
      for (final file in Directory(
        root,
      ).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart') || file.path.endsWith('.g.dart')) {
          continue;
        }
        for (final m in live.allMatches(file.readAsStringSync())) {
          final text = RegExp(
            r'''customSelect\(\s*(?://[^\n]*\s*)*((?:(?:'[^'\n]*'|"[^"\n]*")\s*)+)''',
          ).firstMatch(m[0]!)![1]!.replaceAll(RegExp(r'\s+'), ' ');
          expect(
            texts[text],
            isNull,
            reason: '${file.path} and ${texts[text]} both watch $text',
          );
          texts[text] = file.path;
        }
      }
    }
    expect(texts, isNotEmpty);
    expect(texts.keys, contains(startsWith("\"SELECT 'book details'\"")));
  });
}
