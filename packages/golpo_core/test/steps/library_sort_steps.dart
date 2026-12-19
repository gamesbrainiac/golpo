/// Real steps for the sort scenarios (LIB-307).
///
/// "The current level" is the library root. Picking a sort stores it through
/// [LibrarySortPreference]; the items are then listed in the stored choice's
/// order, as the Library tab does.
library;

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_repository_world.dart';
import 'registry.dart';

LibrarySort _sortNamed(String label) => switch (label) {
  'title' => LibrarySort.title,
  'author' => LibrarySort.author,
  'recently played' => LibrarySort.recentlyPlayed,
  'recently added' => LibrarySort.recentlyAdded,
  'manual' => LibrarySort.manual,
  _ => throw ArgumentError.value(label, 'label', 'Unknown sort'),
};

LibrarySortPreference _preference(LibraryWorld w) =>
    LibrarySortPreference(DriftSettingsStore(w.db));

Future<void> _addBook(LibraryWorld w, String title, [String? author]) async {
  w.memo['book:$title'] = (await w.repo.createBook(
    NewBook(
      title: title,
      author: author,
      // One linked file, so the book can also be bound (LIB-306).
      files: [
        NewBookFile(
          relativePath: '$title.mp3',
          durationMs: 1000,
          link: LinkedLocation(
            documentUri: 'content://docs/$title.mp3',
            grantUri: 'content://docs/$title.mp3',
            displayName: '$title.mp3',
            modifiedAt: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        ),
      ],
    ),
  )).id;
}

/// Registers the LIB-307 steps.
void registerLibrarySortSteps(StepRegistry registry) {
  registry
    ..define(
      'the current level has the book {string} by {string}, the book {string} '
      'by {string} and the book {string} by {string}',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        for (var i = 0; i < 6; i += 2) {
          await _addBook(w, args[i]! as String, args[i + 1]! as String);
        }
      },
    )
    ..define(
      'the current level has the books {string}, {string} and {string}',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        for (final title in args) {
          await _addBook(w, title! as String);
        }
      },
    )
    ..define('the book {string} was played before the book {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      for (var i = 0; i < 2; i++) {
        await w.db
            .into(w.db.progress)
            .insert(
              ProgressCompanion.insert(
                bookId: w.memo['book:${args[i]}']! as String,
                lastPlayedAt: Value(DateTime.utc(2026, 12, 9, 10 + i)),
              ),
            );
      }
    })
    ..define('the user picks the sort {string}', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      await _preference(w).write(_sortNamed(args[0]! as String));
    })
    ..define('the user picked the sort {string}', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      await _preference(w).write(_sortNamed(args[0]! as String));
    })
    ..define('the items are ordered {string}, {string}, {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        final sort = await _preference(w).read();
        final items = await w.repo.listChildrenSorted(null, sort);
        expect([for (final i in items) i.title], args);
      } finally {
        await w.dispose();
      }
    })
    ..define('the sort {string} is applied', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        expect(await _preference(w).read(), _sortNamed(args[0]! as String));
      } finally {
        await w.dispose();
      }
    });
}
