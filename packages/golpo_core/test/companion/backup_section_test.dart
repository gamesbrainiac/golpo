// Tests of the optional `companionTexts` backup section (add-companion-texts
// task 1.11): golden document, round trip in replace and merge, the preserved
// marker, file-missing restore and re-attach, hostile input, and a build
// without the section.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/backup_test_support.dart';
import '../support/companion_backup_device.dart';

/// Regenerate the golden with GOLPO_UPDATE_GOLDENS=1.
final _update = Platform.environment['GOLPO_UPDATE_GOLDENS'] == '1';
final _golden = File(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/backup/companionTexts.json',
);

late CompanionBackupDevice a;
late CompanionBackupDevice b;

/// The golden library: x has a device text, y a plugin text, z an unlinked
/// plugin text whose rows were preserved.
Future<void> _library(CompanionBackupDevice d) async {
  for (final id in ['x', 'y', 'z']) {
    await d.book(id);
  }
  await d.insertText('t-x', bookId: 'x');
  await d.insertText(
    't-y',
    bookId: 'y',
    source: 'plugin',
    pluginId: 'org.golpo.gutenberg',
    pluginItemId: 'g345',
  );
  await d.insertText(
    't-z',
    source: 'plugin',
    pluginId: 'org.golpo.gutenberg',
    pluginItemId: 'g1',
  );
  await d.db.markPreserved('z', 't-z');
  for (final id in ['x', 'y', 'z']) {
    await d.seed(id);
  }
}

BackupSectionRegistry _without(CompanionBackupDevice d) =>
    BackupSectionRegistry();

void main() {
  setUp(() {
    a = CompanionBackupDevice();
    b = CompanionBackupDevice();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  test('the section is exported without bytes, paths or auto matches; '
      'matches the golden', () async {
    await _library(a);
    final backup = await a.export();
    final zip = readZip(Uint8List.fromList(backup));
    final text = zip['sections/companionTexts.json']!.text;
    if (_update) _golden.writeAsStringSync(text);
    expect(text, _golden.readAsStringSync());
    expect(text, isNot(contains('/')));
    final doc = jsonDecode(text) as Map<String, Object?>;
    expect(doc['texts'], hasLength(3));
    final books = (doc['books']! as List).cast<Map<String, Object?>>();
    expect(books.map((b) => (b['matches']! as List).length), [1, 1, 1]);
    expect(
      zip.keys.where((k) => k.contains('Texts/') || k.endsWith('.epub')),
      isEmpty,
    );
    final settings = zip['sections/settings.json']!.text;
    expect(settings, isNot(contains('companion.preserved')));
  });

  test('marker keys never travel in the settings section', () {
    expect(isBackupSettingExcluded('companion.preserved.z', 't-z'), isTrue);
  });

  test('replace round trip: file-missing rows, links, preserved pairing, '
      'idempotent, survive start-up', () async {
    await _library(a);
    final backup = await a.export();
    await b.book('x');
    await b.insertText('old', bookId: 'x');

    await b.import(backup, BackupImportMode.replace);
    final first = await _snapshot(b);
    expect(first['texts'], hasLength(4)); // the old text survives unlinked
    expect(await b.service.linkOf('x'), isNotNull);
    expect((await b.service.linkOf('y'))!.pluginItemId, 'g345');
    expect(await b.db.preservedTextOf('z'), 't-z');
    expect(await b.data('z'), (matches: 1, positions: 1, corrections: 1));
    expect(await b.data('x'), (matches: 1, positions: 1, corrections: 1));
    final x = (await b.service.linkOf('x'))!;
    expect(await b.service.isFileMissing(x), isTrue);

    await b.import(backup, BackupImportMode.replace);
    expect(await _snapshot(b), first);

    // The start-up sweep keeps rows without a folder.
    await b.service.start();
    expect(await b.textRows(), hasLength(4));
  });

  test('merge: the library wins, a second import changes nothing', () async {
    await _library(a);
    final backup = await a.export();
    await b.book('x');
    await b.insertText('mine', bookId: 'x');
    await b.seed('x');

    final result = await b.import(backup, BackupImportMode.merge);
    expect(result.restoredBookIds, unorderedEquals(['y', 'z']));
    expect((await b.service.linkOf('x'))!.id, 'mine');
    expect(await b.service.linkOf('y'), isNotNull);
    expect(await b.db.preservedTextOf('z'), 't-z');
    final first = await _snapshot(b);
    final notice = result.notices
        .where((n) => n.sectionId == 'companionTexts')
        .map((n) => n.message);
    expect(notice.single, startsWith('2 companion text entries'));
    await b.import(backup, BackupImportMode.merge);
    expect(await _snapshot(b), first);
  });

  test('entries of a book this import did not write are counted, not '
      'restored', () async {
    await _library(a);
    final backup = await a.export();
    await b.book('x'); // kept as it is: its text entry is not restored
    await b.import(backup, BackupImportMode.merge);
    expect(await b.service.linkOf('x'), isNull);
    expect(await b.service.linkOf('y'), isNotNull);
    expect(await b.db.preservedTextOf('z'), 't-z');
    expect(await b.data('x'), (matches: 0, positions: 0, corrections: 0));
  });

  test('a build without the section reads the backup', () async {
    await _library(a);
    final backup = await a.export();
    final result = await b.import(
      backup,
      BackupImportMode.merge,
      registry: _without(b),
    );
    expect(result.restoredBookIds, hasLength(3));
    expect(await b.textRows(), isEmpty);
    expect(
      result.notices.where((n) => n.sectionId == 'companionTexts'),
      isNotEmpty,
    );
    expect(await b.db.preservedTextOf('z'), isNull);
  });

  test('the golden document is read by this build', () async {
    for (final id in ['x', 'y', 'z']) {
      await a.book(id);
    }
    final doc = jsonDecode(_golden.readAsStringSync());
    final backup = await a.export(sections: _crafted({'companionTexts': doc}));
    await b.import(backup, BackupImportMode.replace);
    expect((await b.service.linkOf('x'))!.id, 't-x');
    expect(await b.db.preservedTextOf('z'), 't-z');
    expect(await b.data('y'), (matches: 1, positions: 1, corrections: 1));
  });

  group('hostile input fails the section alone', () {
    Future<void> reject(Object? doc) async {
      await a.book('x');
      final backup = await a.export(
        sections: _crafted({'companionTexts': doc}),
      );
      final result = await b.import(backup, BackupImportMode.merge);
      expect(result.restoredBookIds, ['x']);
      expect(result.restoredSections, isNot(contains('companionTexts')));
      expect(await b.textRows(), isEmpty);
    }

    test('wrong type', () => reject('nope'));
    test('missing lists', () => reject({'texts': 1, 'books': <Object?>[]}));
    test(
      'too many texts',
      () => reject({
        'texts': List<Object?>.filled(
          CompanionTextLimits.maxBackupTexts + 1,
          1,
        ),
        'books': <Object?>[],
      }),
    );
  }, tags: 'security');

  test('bad entries are dropped and counted; others restored', () async {
    await a.book('x');
    String sha() => 'a' * 64;
    Map<String, Object?> text(String id, {Object? hash, String? format}) => {
      'id': id,
      'format': format ?? 'epub',
      'title': 'T',
      'authors': '',
      'language': null,
      'sourceKind': 'device',
      'pluginId': null,
      'pluginItemId': null,
      'size': 10,
      'sha256': hash ?? sha(),
      'convertedVersion': 1,
      'wholeBookEstimate': false,
      'importedAtMs': 0,
      'book': {'id': 'x', 'hash': 'hash-x'},
      'preservedFor': <Object?>[],
    };
    final backup = await a.export(
      sections: _crafted({
        'companionTexts': {
          'texts': [
            text('../evil'),
            text('bad-hash', hash: 'xyz'),
            text('bad-format', format: 'pdf'),
            text('x' * 65),
            {...text('long'), 'title': 'T' * 5000},
            {...text('size'), 'size': CompanionTextLimits.maxFileBytes + 1},
            text('good'),
            'junk',
          ],
          'books': [
            {
              'id': 'x',
              'hash': 'hash-x',
              'matches': [
                {
                  'audioChapterIndex': -1,
                  'textChapterIndex': 0,
                  'confidence': 1,
                },
                {
                  'audioChapterIndex': 0,
                  'textChapterIndex': 0,
                  'confidence': 2,
                },
                {
                  'audioChapterIndex': 1,
                  'textChapterIndex': 1,
                  'confidence': 1,
                },
              ],
              'corrections': ['junk'],
              'position': {'textChapter': 'a'},
            },
          ],
        },
      }),
    );
    await b.import(backup, BackupImportMode.merge);
    expect((await b.textRows()).map((r) => r.id), ['good']);
  });

  test('the whole-book switch of a text comes back as the backup says for '
      'the same audiobook (task 1.30)', () async {
    await a.book('x');
    await a.link('x');
    expect(await WholeBookEstimateStore(a.db).set('x', on: true), isTrue);
    final backup = await a.export();
    await b.import(backup, BackupImportMode.merge);
    expect(await WholeBookEstimateStore(b.db).isOn('x'), isTrue);
  });

  test('a book whose hash differs is not mapped', () async {
    await a.book('x');
    final doc = {
      'texts': [
        {
          'id': 't1',
          'format': 'txt',
          'title': 'T',
          'authors': '',
          'language': null,
          'sourceKind': 'device',
          'pluginId': null,
          'pluginItemId': null,
          'size': 1,
          'sha256': 'b' * 64,
          'convertedVersion': 1,
          'wholeBookEstimate': true,
          'importedAtMs': 0,
          'book': {'id': 'x', 'hash': 'another-hash'},
          'preservedFor': <Object?>[],
        },
      ],
      'books': <Object?>[],
    };
    final backup = await a.export(sections: _crafted({'companionTexts': doc}));
    await b.import(backup, BackupImportMode.merge);
    expect(await b.service.linkOf('x'), isNull);
    expect((await b.textRows()).single.bookId, isNull);
  });

  group('file missing', () {
    Future<(CompanionTextLink, List<int>)> restored() async {
      await a.book('x');
      final link = await a.link('x');
      await a.seed('x');
      final backup = await a.export();
      await b.import(backup, BackupImportMode.merge);
      return (link, backup);
    }

    test('restored row has no folder and survives start-up; a file with the '
        'same hash is accepted with the saved data', () async {
      final (link, _) = await restored();
      final row = (await b.service.linkOf('x'))!;
      expect(row.id, link.id);
      expect(row.sha256, link.sha256);
      expect(await b.service.isFileMissing(row), isTrue);
      await b.service.start();
      expect(await b.service.linkOf('x'), isNotNull);

      final out = await b.service.reattachFile(
        'x',
        await b.pick('again.epub', b.fixture('sample-book.epub')),
      );
      expect(out, isA<CompanionReattached>(), reason: '$out');
      expect((out as CompanionReattached).hashMatched, isTrue);
      final now = (await b.service.linkOf('x'))!;
      expect(await b.service.isFileMissing(now), isFalse);
      expect(await b.data('x'), (matches: 1, positions: 1, corrections: 1));
      await b.service.start();
      expect(await b.service.linkOf('x'), isNotNull);
      expect(await b.service.isFileMissing(now), isFalse);
    });

    test('a different file asks first and changes nothing', () async {
      await restored();
      final other = await b.pick(
        'o.txt',
        utf8.encode('A different plain text file.\n'),
      ); // a different hash
      final out = await b.service.reattachFile('x', other);
      expect(out, isA<CompanionReattachNeedsConfirmation>(), reason: '$out');
      final row = (await b.service.linkOf('x'))!;
      expect(await b.service.isFileMissing(row), isTrue);
      expect(
        Directory('${b.storage}/Texts').existsSync() &&
            Directory('${b.storage}/Texts').listSync().isNotEmpty,
        isFalse,
      );

      final ok = await b.service.reattachFile(
        'x',
        other,
        acceptDifferent: true,
      );
      expect(ok, isA<CompanionReattached>(), reason: '$ok');
      expect((ok as CompanionReattached).hashMatched, isFalse);
      expect(await b.data('x'), (matches: 1, positions: 1, corrections: 1));
    });

    test('re-attaching an unlinked-and-preserved text keeps its marker '
        'consistent', () async {
      await b.book('z');
      await b.insertText(
        't-z',
        source: 'plugin',
        pluginId: 'p',
        pluginItemId: 'i',
      );
      expect(
        await b.service.reattachFile(
          'z',
          await b.pick('f.epub', b.fixture('sample-book.epub')),
        ),
        isA<CompanionNothingToReattach>(),
      );
    });
  });
}

BackupSectionRegistry _crafted(Map<String, Object?> docs) {
  final r = BackupSectionRegistry();
  for (final MapEntry(:key, :value) in docs.entries) {
    r.register(
      FunctionBackupSection(
        id: key,
        version: 1,
        export: (_) async => BackupSectionExport(value),
      ),
    );
  }
  return r;
}

/// Rows of the library that the section owns, as comparable values.
Future<Map<String, Object?>> _snapshot(CompanionBackupDevice d) async => {
  'texts': [
    for (final r
        in await d.textRows()
          ..sort((p, q) => p.id.compareTo(q.id)))
      '${r.id}/${r.bookId}/${r.sha256}/${r.sourceKind}/${r.pluginItemId}',
  ],
  'markers': [
    for (final r in await d.db.select(d.db.settings).get())
      if (r.key.startsWith('companion.preserved.')) '${r.key}=${r.value}',
  ],
  'data': [
    for (final id in ['x', 'y', 'z']) '$id:${await d.data(id)}',
  ],
};
