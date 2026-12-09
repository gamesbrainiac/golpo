import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

final _invalidPath = isA<LibraryException>().having(
  (e) => e.kind,
  'kind',
  LibraryErrorKind.invalidPath,
);

final class _Root implements StorageRoot {
  _Root(this.path);

  @override
  String path;
}

void main() {
  group('RelativePath rejects', () {
    final bad = <String, String>{
      'parent': '../x',
      'nested parent': 'a/../../x',
      'dot then parents': 'a/./../..',
      'only parent': '..',
      'trailing parent': 'a/..',
      'backslash parent': r'..\x',
      'mixed separators': r'a\..\..\x',
      'absolute': '/abs',
      'drive backslash': r'C:\x',
      'drive slash': 'c:/x',
      'drive only': 'C:',
      'unc': r'\\server\share',
      'home': '~/x',
      'bare home': '~',
      'repeated separator': 'a//b',
      'trailing separator': 'a/',
      'empty': '',
      'only dot': '.',
      'dot slash': './',
      'nul': 'a\u0000b',
      'newline': 'a\nb',
      'tab': 'a\tb',
      'delete': 'a\u007Fb',
      'too long': 'a/${'b' * 1100}',
      'segment too long': 'c' * 256,
    };
    bad.forEach((name, input) {
      test(name, () {
        expect(() => RelativePath.parse(input), throwsA(_invalidPath));
        expect(RelativePath.tryParse(input), isNull);
      });
    });
  });

  group('RelativePath accepts', () {
    const good = <String, String>{
      'a.mp3': 'a.mp3',
      'a/b/c.mp3': 'a/b/c.mp3',
      './a.mp3': 'a.mp3',
      'a/./b': 'a/b',
      r'a\b.mp3': 'a/b.mp3',
      '%2e%2e/x': '%2e%2e/x',
      '..a/b..': '..a/b..',
      '.hidden': '.hidden',
      'Éclair/ñ 日本.mp3': 'Éclair/ñ 日本.mp3',
      'with:colon.mp3': 'with:colon.mp3',
      'a/~b': 'a/~b',
    };
    good.forEach((input, expected) {
      test(input, () {
        final path = RelativePath.parse(input);
        expect(path.value, expected);
        expect(path.segments.join('/'), expected);
      });
    });

    test('keeps Unicode composition as given', () {
      const nfd = 'e\u0301.mp3';
      expect(RelativePath.parse(nfd).value, nfd);
      expect(RelativePath.parse(nfd), isNot(RelativePath.parse('\u00e9.mp3')));
    });

    test('join validates the child', () {
      expect(RelativePath.parse('a').join('b.mp3').value, 'a/b.mp3');
      expect(() => RelativePath.parse('a').join('../b'), throwsA(_invalidPath));
    });
  });

  group('StorageResolver', () {
    test('resolves under a POSIX root', () {
      const r = StorageResolver(FixedStorageRoot('/data/app/'));
      expect(
        r.resolve(RelativePath.parse('Books/x/a.mp3')),
        '/data/app/Books/x/a.mp3',
      );
    });

    test('resolves under a Windows root', () {
      const r = StorageResolver(FixedStorageRoot(r'C:\data\app'));
      expect(
        r.resolve(RelativePath.parse('Books/a.mp3')),
        r'C:\data\app\Books\a.mp3',
      );
    });

    test('resolves under the file system root', () {
      const r = StorageResolver(FixedStorageRoot('/'));
      expect(r.resolve(RelativePath.parse('a')), '/a');
    });

    test('refuses a relative root', () {
      const r = StorageResolver(FixedStorageRoot('data/app'));
      expect(() => r.resolve(RelativePath.parse('a')), throwsA(_invalidPath));
    });

    test('tryResolveStored returns null for unsafe stored values', () {
      const r = StorageResolver(FixedStorageRoot('/data'));
      expect(r.tryResolveStored('../etc/passwd'), isNull);
      expect(r.tryResolveStored('/etc/passwd'), isNull);
      expect(r.tryResolveStored('ok/a.mp3'), '/data/ok/a.mp3');
    });

    test('relativize round-trips and refuses outside paths', () {
      const r = StorageResolver(FixedStorageRoot('/data/app'));
      expect(r.relativize('/data/app/Books/a.mp3').value, 'Books/a.mp3');
      expect(() => r.relativize('/data/app'), throwsA(_invalidPath));
      expect(() => r.relativize('/data/app2/a'), throwsA(_invalidPath));
      expect(() => r.relativize('/data/other/a'), throwsA(_invalidPath));
      expect(() => r.relativize('/data/app/../x'), throwsA(_invalidPath));
      expect(() => r.relativize('/data/app/a/../../x'), throwsA(_invalidPath));
    });

    test('root swap: same relative path resolves under the new root, '
        'database untouched', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = DriftLibraryRepository(db);
      final root = _Root('/containers/A/Documents');
      final resolver = StorageResolver(root);

      final book = await repo.createBook(
        const NewBook(
          title: 'Moved',
          coverPath: 'Covers/m.jpg',
          files: [NewBookFile(relativePath: 'Books/m/part1.mp3')],
        ),
      );
      Future<List<String>> rows() async => [
        for (final p in await db.select(db.bookParts).get()) p.relativePath,
      ];
      final before = await rows();
      final stored = (await repo.getBook(book.id))!.files.single.relativePath;
      expect(
        resolver.resolve(RelativePath.parse(stored)),
        '/containers/A/Documents/Books/m/part1.mp3',
      );

      root.path = '/containers/B/Documents';
      final again = (await repo.getBook(book.id))!.files.single.relativePath;
      expect(again, stored);
      expect(
        resolver.resolve(RelativePath.parse(again)),
        '/containers/B/Documents/Books/m/part1.mp3',
      );
      expect(await rows(), before);
      expect(before.single, isNot(contains('containers')));
    });
  });

  group('repository enforces the guard', () {
    late LibraryDatabase db;
    late DriftLibraryRepository repo;

    setUp(() {
      db = LibraryDatabase(NativeDatabase.memory());
      repo = DriftLibraryRepository(db);
    });
    tearDown(() => db.close());

    for (final bad in ['../x', '/abs', r'C:\x', 'a//b', '']) {
      test('createBook rejects file path "$bad" and writes nothing', () async {
        await expectLater(
          repo.createBook(
            NewBook(
              title: 'Bad',
              files: [
                const NewBookFile(relativePath: 'ok.mp3'),
                NewBookFile(relativePath: bad),
              ],
            ),
          ),
          throwsA(_invalidPath),
        );
        expect(await repo.listChildren(null), isEmpty);
        expect(await db.select(db.bookParts).get(), isEmpty);
      });
    }

    test('createBook rejects an unsafe cover path', () async {
      await expectLater(
        repo.createBook(const NewBook(title: 'Bad', coverPath: '../c.jpg')),
        throwsA(_invalidPath),
      );
      expect(await repo.listChildren(null), isEmpty);
    });

    test('stores the normalised path', () async {
      final book = await repo.createBook(
        const NewBook(
          title: 'Norm',
          files: [NewBookFile(relativePath: r'./a\b.mp3')],
        ),
      );
      expect(
        (await repo.getBook(book.id))!.files.single.relativePath,
        'a/b.mp3',
      );
    });
  });
}
