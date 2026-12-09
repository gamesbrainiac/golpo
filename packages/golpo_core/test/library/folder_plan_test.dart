import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// A file entry with a plausible size.
ScannedFile f(String dir, String name, {int size = 100}) =>
    ScannedFile(name: name, path: '$dir/$name', sizeBytes: size);

ScannedFolder dir(
  String parent,
  String name, {
  List<String> files = const [],
  List<ScannedFile> extra = const [],
  List<ScannedFolder> folders = const [],
}) {
  final path = '$parent/$name';
  return ScannedFolder(
    name: name,
    path: path,
    files: [for (final n in files) f(path, n), ...extra],
    folders: folders,
  );
}

List<String> partNames(PlannedItem? item) => [
  for (final p in (item! as PlannedBook).parts) p.name,
];

/// A compact outline: `title[part,part]` for books, `title{...}` for folders.
String outline(PlannedItem? item) => switch (item) {
  null => 'none',
  PlannedBook(:final title, :final parts) =>
    '$title[${parts.map((p) => p.name).join(',')}]',
  PlannedFolder(:final title, :final children) =>
    '$title{${children.map(outline).join(' ')}}',
};

void main() {
  group('flat folder', () {
    test('one book, parts in natural order', () {
      final plan = planFolderImport(
        dir('/in', 'Book', files: ['Part 2.mp3', 'Part 10.mp3', 'Part 1.mp3']),
      );
      expect(outline(plan.root), 'Book[Part 1.mp3,Part 2.mp3,Part 10.mp3]');
      expect(plan.books, hasLength(1));
    });

    test('a single audio file is a one-part book', () {
      final plan = planFolderImport(dir('/in', 'Solo', files: ['a.m4b']));
      expect(outline(plan.root), 'Solo[a.m4b]');
    });

    test('leading zeros and mixed case', () {
      final plan = planFolderImport(
        dir('/in', 'B', files: ['10.mp3', '02.mp3', '1.MP3', '2.mp3', 'a.mp3']),
      );
      expect(partNames(plan.root), [
        '1.MP3',
        '2.mp3',
        '02.mp3',
        '10.mp3',
        'a.mp3',
      ]);
    });

    test('all supported formats count as audio, case-insensitively', () {
      final names = [
        for (final e in ['mp3', 'm4a', 'm4b', 'opus', 'flac', 'wav', 'aac'])
          'x.${e.toUpperCase()}',
      ];
      final plan = planFolderImport(dir('/in', 'B', files: names));
      expect(partNames(plan.root), hasLength(7));
    });

    test('deterministic when names tie ignoring case', () {
      final a = planFolderImport(dir('/in', 'B', files: ['a.mp3', 'A.mp3']));
      final b = planFolderImport(dir('/in', 'B', files: ['A.mp3', 'a.mp3']));
      expect(partNames(a.root), partNames(b.root));
    });

    test('part paths are the full source paths', () {
      final plan = planFolderImport(dir('/in', 'B', files: ['1.mp3']));
      expect((plan.root! as PlannedBook).parts.single.path, '/in/B/1.mp3');
    });
  });

  group('cover files', () {
    String? coverOf(List<String> names) =>
        (planFolderImport(dir('/in', 'B', files: ['1.mp3', ...names])).root!
                as PlannedBook)
            .coverFilePath;

    test('cover.jpg', () => expect(coverOf(['cover.jpg']), '/in/B/cover.jpg'));
    test('case-insensitive', () {
      expect(coverOf(['COVER.PNG']), '/in/B/COVER.PNG');
    });
    test('folder and front names', () {
      expect(coverOf(['Folder.jpeg']), '/in/B/Folder.jpeg');
      expect(coverOf(['front.png']), '/in/B/front.png');
    });
    test('cover beats folder beats front', () {
      expect(
        coverOf(['front.jpg', 'folder.jpg', 'cover.jpg']),
        endsWith('/cover.jpg'),
      );
      expect(coverOf(['front.jpg', 'folder.jpg']), endsWith('/folder.jpg'));
    });
    test('jpg beats jpeg beats png', () {
      expect(
        coverOf(['cover.png', 'cover.jpeg', 'cover.jpg']),
        endsWith('.jpg'),
      );
      expect(coverOf(['cover.png', 'cover.jpeg']), endsWith('.jpeg'));
    });
    test('other images and names are not covers', () {
      expect(
        coverOf(['photo.jpg', 'cover.gif', 'cover.txt', 'covers.jpg']),
        isNull,
      );
    });
    test('an empty image is not a cover', () {
      final plan = planFolderImport(
        ScannedFolder(
          name: 'B',
          path: '/in/B',
          files: [f('/in/B', '1.mp3'), f('/in/B', 'cover.jpg', size: 0)],
        ),
      );
      expect((plan.root! as PlannedBook).coverFilePath, isNull);
    });
    test('the cover file is not listed as ignored', () {
      final plan = planFolderImport(
        dir('/in', 'B', files: ['1.mp3', 'cover.jpg', 'notes.txt']),
      );
      expect([for (final i in plan.ignored) i.path], ['/in/B/notes.txt']);
    });
  });

  group('disc folders', () {
    test('CD1/CD2 become one book, discs in natural order', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'Big Book',
          folders: [
            dir('/in/Big Book', 'CD10', files: ['01.mp3']),
            dir('/in/Big Book', 'CD2', files: ['02.mp3', '01.mp3']),
            dir('/in/Big Book', 'CD1', files: ['10.mp3', '2.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'Big Book[2.mp3,10.mp3,01.mp3,02.mp3,01.mp3]');
      expect(
        [for (final p in (plan.root! as PlannedBook).parts) p.path],
        [
          '/in/Big Book/CD1/2.mp3',
          '/in/Big Book/CD1/10.mp3',
          '/in/Big Book/CD2/01.mp3',
          '/in/Big Book/CD2/02.mp3',
          '/in/Big Book/CD10/01.mp3',
        ],
      );
    });

    test('Disc 2 / Disk 03 - Title names count', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'B',
          folders: [
            dir('/in/B', 'Disc 2', files: ['a.mp3']),
            dir('/in/B', 'disk 03 - The End', files: ['b.mp3']),
            dir('/in/B', 'Disc 1', files: ['c.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'B[c.mp3,a.mp3,b.mp3]');
    });

    test('loose audio comes before the discs', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'B',
          files: ['intro.mp3'],
          folders: [
            dir('/in/B', 'CD1', files: ['1.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'B[intro.mp3,1.mp3]');
    });

    test('the cover of the book folder beats a disc cover', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'B',
          files: ['front.png'],
          folders: [
            dir('/in/B', 'CD1', files: ['1.mp3', 'cover.jpg']),
          ],
        ),
      );
      expect((plan.root! as PlannedBook).coverFilePath, '/in/B/front.png');
    });

    test('with no cover in the book folder the first disc cover is used', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'B',
          folders: [
            dir('/in/B', 'CD1', files: ['1.mp3']),
            dir('/in/B', 'CD2', files: ['1.mp3', 'cover.jpg']),
          ],
        ),
      );
      expect((plan.root! as PlannedBook).coverFilePath, '/in/B/CD2/cover.jpg');
    });

    test('a disc-named folder next to ordinary sub-folders stays a book', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'Series',
          folders: [
            dir('/in/Series', 'CD1', files: ['1.mp3']),
            dir('/in/Series', 'Book B', files: ['1.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'Series{Book B[1.mp3] CD1[1.mp3]}');
    });

    test('a disc folder with its own audio sub-folders is not a disc', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'S',
          folders: [
            dir(
              '/in/S',
              'CD1',
              folders: [
                dir('/in/S/CD1', 'A', files: ['1.mp3']),
              ],
            ),
          ],
        ),
      );
      expect(outline(plan.root), 'S{CD1{A[1.mp3]}}');
    });

    test('names that only look like discs are ordinary folders', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'S',
          folders: [
            dir('/in/S', 'Discovery', files: ['1.mp3']),
            dir('/in/S', 'CDs of 1999', files: ['1.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'S{CDs of 1999[1.mp3] Discovery[1.mp3]}');
    });
  });

  group('nested subfolders', () {
    test('one book per subfolder, in a library folder', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'Library',
          folders: [
            dir('/in/Library', 'Book B', files: ['1.mp3', '2.mp3']),
            dir('/in/Library', 'Book A', files: ['1.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'Library{Book A[1.mp3] Book B[1.mp3,2.mp3]}');
      expect(plan.books, hasLength(2));
    });

    test('subfolders sort naturally', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'L',
          folders: [
            dir('/in/L', 'Book 10', files: ['a.mp3']),
            dir('/in/L', 'Book 2', files: ['a.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'L{Book 2[a.mp3] Book 10[a.mp3]}');
    });

    test('folders of folders mirror the structure', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'Authors',
          folders: [
            dir(
              '/in/Authors',
              'Tolkien',
              folders: [
                dir('/in/Authors/Tolkien', 'Hobbit', files: ['1.mp3']),
                dir('/in/Authors/Tolkien', 'LotR', files: ['1.mp3']),
              ],
            ),
            dir(
              '/in/Authors',
              'Adams',
              folders: [
                dir('/in/Authors/Adams', 'Hitchhiker', files: ['1.mp3']),
              ],
            ),
          ],
        ),
      );
      expect(
        outline(plan.root),
        'Authors{Adams{Hitchhiker[1.mp3]} Tolkien{Hobbit[1.mp3] LotR[1.mp3]}}',
      );
    });

    test('a single wrapped book still mirrors its folders', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'W',
          folders: [
            dir('/in/W', 'Only', files: ['1.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'W{Only[1.mp3]}');
    });

    test('subfolders without audio are left out and reported', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'L',
          folders: [
            dir('/in/L', 'Scans', files: ['page1.jpg']),
            dir('/in/L', 'Empty'),
            dir('/in/L', 'Book', files: ['1.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'L{Book[1.mp3]}');
      expect(
        plan.ignored
            .where((i) => i.reason == IgnoreReason.noAudioInside)
            .map((i) => i.path),
        unorderedEquals(['/in/L/Scans', '/in/L/Empty']),
      );
    });
  });

  group('mixed content', () {
    test('loose audio becomes a book first, then the subfolders', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'Mixed',
          files: ['bonus.mp3'],
          folders: [
            dir('/in/Mixed', 'Book A', files: ['1.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'Mixed{Mixed[bonus.mp3] Book A[1.mp3]}');
    });

    test('the loose book takes the loose cover only', () {
      final plan = planFolderImport(
        dir(
          '/in',
          'Mixed',
          files: ['bonus.mp3', 'cover.jpg'],
          folders: [
            dir('/in/Mixed', 'A', files: ['1.mp3', 'folder.jpg']),
          ],
        ),
      );
      final root = plan.root! as PlannedFolder;
      expect(
        (root.children[0] as PlannedBook).coverFilePath,
        '/in/Mixed/cover.jpg',
      );
      expect(
        (root.children[1] as PlannedBook).coverFilePath,
        '/in/Mixed/A/folder.jpg',
      );
    });
  });

  group('junk', () {
    test('hidden, system, non-audio, empty and links are left out', () {
      final plan = planFolderImport(
        ScannedFolder(
          name: 'B',
          path: '/in/B',
          files: [
            f('/in/B', '1.mp3'),
            f('/in/B', '.hidden.mp3'),
            f('/in/B', '._1.mp3'),
            f('/in/B', '.DS_Store'),
            f('/in/B', 'Thumbs.db'),
            f('/in/B', 'desktop.ini'),
            f('/in/B', 'empty.mp3', size: 0),
            f('/in/B', 'notes.txt'),
            f('/in/B', 'movie.mp4'),
            f('/in/B', 'noextension'),
            f('/in/B', 'mp3'),
            const ScannedFile(
              name: 'link.mp3',
              path: '/in/B/link.mp3',
              sizeBytes: 0,
              isSymlink: true,
            ),
            const ScannedFile(
              name: 'pipe.mp3',
              path: '/in/B/pipe.mp3',
              sizeBytes: 0,
              isOther: true,
            ),
          ],
          folders: [
            dir('/in/B', '__MACOSX', files: ['1.mp3']),
            dir('/in/B', '.git', files: ['2.mp3']),
          ],
        ),
      );
      expect(outline(plan.root), 'B[1.mp3]');
      final reasons = {for (final i in plan.ignored) i.path: i.reason};
      expect(reasons['/in/B/.hidden.mp3'], IgnoreReason.hidden);
      expect(reasons['/in/B/._1.mp3'], IgnoreReason.hidden);
      expect(reasons['/in/B/.DS_Store'], IgnoreReason.hidden);
      expect(reasons['/in/B/Thumbs.db'], IgnoreReason.systemFile);
      expect(reasons['/in/B/desktop.ini'], IgnoreReason.systemFile);
      expect(reasons['/in/B/__MACOSX'], IgnoreReason.systemFile);
      expect(reasons['/in/B/.git'], IgnoreReason.hidden);
      expect(reasons['/in/B/empty.mp3'], IgnoreReason.emptyFile);
      expect(reasons['/in/B/notes.txt'], IgnoreReason.notAudio);
      expect(reasons['/in/B/movie.mp4'], IgnoreReason.notAudio);
      expect(reasons['/in/B/noextension'], IgnoreReason.notAudio);
      expect(reasons['/in/B/mp3'], IgnoreReason.notAudio);
      expect(reasons['/in/B/link.mp3'], IgnoreReason.symlink);
      expect(reasons['/in/B/pipe.mp3'], IgnoreReason.specialFile);
    });

    test('a folder of only junk has no audio', () {
      final plan = planFolderImport(
        dir('/in', 'B', files: ['readme.txt', 'cover.jpg', '.DS_Store']),
      );
      expect(plan.root, isNull);
      expect(plan.books, isEmpty);
    });
  });

  group('empty and limits', () {
    test('an empty folder has no audio', () {
      expect(planFolderImport(dir('/in', 'Empty')).root, isNull);
    });

    test('a tree nested too deeply throws tooDeep', () {
      var node = dir('/in/a/b/c', 'd', files: ['1.mp3']);
      for (final name in ['c', 'b', 'a']) {
        node = ScannedFolder(name: name, path: '/x/$name', folders: [node]);
      }
      expect(
        () => planFolderImport(
          node,
          limits: const FolderImportLimits(maxDepth: 2),
        ),
        throwsA(
          isA<FolderScanException>().having(
            (e) => e.kind,
            'kind',
            FolderScanErrorKind.tooDeep,
          ),
        ),
      );
      // At the limit it still works.
      expect(
        planFolderImport(
          node,
          limits: const FolderImportLimits(maxDepth: 3),
        ).root,
        isNotNull,
      );
    });

    test('too many entries throws tooManyEntries', () {
      final folder = dir(
        '/in',
        'B',
        files: [for (var i = 0; i < 11; i++) '$i.mp3'],
      );
      expect(
        () => planFolderImport(
          folder,
          limits: const FolderImportLimits(maxEntries: 10),
        ),
        throwsA(
          isA<FolderScanException>().having(
            (e) => e.kind,
            'kind',
            FolderScanErrorKind.tooManyEntries,
          ),
        ),
      );
    });
  });
}
