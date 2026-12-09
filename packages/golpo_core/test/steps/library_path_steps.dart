/// Steps for the relative file reference scenarios (LIB-103).
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_repository_world.dart';
import 'registry.dart';

/// A storage root whose path the scenario can change.
final class _SwappableRoot implements StorageRoot {
  @override
  String path = '/var/mobile/Containers/Data/Application/AAAA/Documents';
}

const _swapped = '/var/mobile/Containers/Data/Application/BBBB/Documents';

/// Registers the relative file reference steps.
void registerLibraryPathSteps(StepRegistry registry) {
  registry.define(
    'books were imported when the app container had one absolute path',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final root = _SwappableRoot();
      w.memo['root'] = root;
      for (final title in ['One', 'Two']) {
        await w.repo.createBook(
          NewBook(
            title: title,
            files: [
              NewBookFile(relativePath: 'Books/$title/part1.mp3'),
              NewBookFile(relativePath: 'Books/$title/part2.mp3'),
            ],
          ),
        );
      }
      final paths = await _resolvedPaths(w, root);
      expect(paths, hasLength(4));
      expect(paths, everyElement(startsWith(root.path)));
      w.memo['relative'] = await _storedPaths(w);
    },
  );

  registry.define('the app launches after an update that changes that path', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    (w.memo['root']! as _SwappableRoot).path = _swapped;
    await w.relaunch();
  });

  registry.define('all books still resolve to their files', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      final root = w.memo['root']! as _SwappableRoot;
      expect(await _storedPaths(w), w.memo['relative']);
      final paths = await _resolvedPaths(w, root);
      expect(paths, hasLength(4));
      expect(paths, everyElement(startsWith('$_swapped/')));
      expect(paths, contains('$_swapped/Books/One/part1.mp3'));
    } finally {
      await w.dispose();
    }
  });

  registry.define('a stored relative path contains {string}', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    w.memo['root'] = _SwappableRoot();
    await w.repo.createBook(
      const NewBook(
        title: 'Tampered',
        files: [NewBookFile(relativePath: 'part1.mp3')],
      ),
    );
    // Written behind the repository's back, as a corrupted database or a
    // hostile backup would.
    await w.db
        .update(w.db.bookParts)
        .write(BookPartsCompanion(relativePath: Value('x/${args[0]}/y.mp3')));
  });

  registry.define('it is rejected and treated as a missing file', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    try {
      final resolver = StorageResolver(w.memo['root']! as StorageRoot);
      final stored = await _storedPaths(w);
      expect(stored, hasLength(1));
      expect(RelativePath.tryParse(stored.single), isNull);
      expect(
        () => RelativePath.parse(stored.single),
        throwsA(
          isA<LibraryException>().having(
            (e) => e.kind,
            'kind',
            LibraryErrorKind.invalidPath,
          ),
        ),
      );
      expect(resolver.tryResolveStored(stored.single), isNull);
    } finally {
      await w.dispose();
    }
  });
}

Future<List<String>> _storedPaths(LibraryWorld w) async => [
  for (final p in await (w.db.select(
    w.db.bookParts,
  )..orderBy([(t) => OrderingTerm.asc(t.relativePath)])).get())
    p.relativePath,
];

Future<List<String>> _resolvedPaths(LibraryWorld w, StorageRoot root) async {
  final resolver = StorageResolver(root);
  return [
    for (final stored in await _storedPaths(w))
      resolver.tryResolveStored(stored) ?? 'MISSING',
  ];
}
