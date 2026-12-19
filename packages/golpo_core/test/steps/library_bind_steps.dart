/// Real steps for the bind and unbind scenarios (LIB-306).
///
/// "The current level" is the library root. Books are single-file linked
/// books (only those can be bound), found by title through the memo.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_repository_world.dart';
import 'registry.dart';

NewBookFile _file(String title) => NewBookFile(
  relativePath: '$title.mp3',
  durationMs: 1000,
  link: LinkedLocation(
    documentUri: 'content://docs/$title.mp3',
    grantUri: 'content://docs/$title.mp3',
    displayName: '$title.mp3',
    modifiedAt: DateTime.fromMillisecondsSinceEpoch(1000),
  ),
);

Future<void> _add(
  LibraryWorld w,
  String title, {
  String? author,
  String? cover,
}) async {
  w.memo['book:$title'] = (await w.repo.createBook(
    NewBook(
      title: title,
      author: author,
      coverPath: cover,
      files: [_file(title)],
    ),
  )).id;
}

List<String> _ids(LibraryWorld w, List<Object?> titles) => [
  for (final t in titles) w.memo['book:$t']! as String,
];

Future<List<LibraryItem>> _level(LibraryWorld w) => w.repo.listChildren(null);

/// Registers the LIB-306 steps.
void registerLibraryBindSteps(StepRegistry registry) {
  registry
    ..define('the current level has the books {string} and {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      for (final t in args) {
        await _add(w, t! as String);
      }
    })
    ..define('the user binds the books {string}, {string} and {string}', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      final outcome = await LibraryBinder(w.db).bind(_ids(w, args));
      expect(outcome.refusal, isNull);
    })
    ..define('the current level lists {int} book', (ctx, args) async {
      expect(await _level(LibraryWorld.of(ctx)), hasLength(args[0]! as int));
    })
    ..define(
      'the bound book has the parts {string}, {string} and {string} in order',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        try {
          final details = await w.repo.getBook((await _level(w)).single.id);
          expect(
            [for (final f in details!.files) f.relativePath],
            [for (final t in args) '$t.mp3'],
          );
        } finally {
          await w.dispose();
        }
      },
    )
    ..define('binding the books {string} and {string} starts', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      w.memo['proposedTitle'] = await LibraryBinder(w.db)
          .proposedTitle(_ids(w, args));
    })
    ..define('the user is asked for a title', (ctx, args) {
      expect(LibraryWorld.of(ctx).memo['proposedTitle'], isNotNull);
    })
    ..define('the proposed title is {string}', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        expect(w.memo['proposedTitle'], args[0]);
      } finally {
        await w.dispose();
      }
    })
    ..define(
      'a bound book {string} made of the books {string} and {string} with '
      'their own metadata',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        await _add(w, args[1]! as String, author: 'Ann', cover: 'Covers/a.jpg');
        await _add(w, args[2]! as String, author: 'Bob', cover: 'Covers/b.jpg');
        final outcome = await LibraryBinder(w.db)
            .bind(_ids(w, [args[1], args[2]]), title: args[0]! as String);
        expect(outcome.refusal, isNull);
        w.memo['boundId'] = outcome.book!.id;
      },
    )
    ..define('the user unbinds the book {string}', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final id = (await _level(w)).firstWhere((i) => i.title == args[0]).id;
      final outcome = await LibraryBinder(w.db).unbind(id);
      expect(outcome.refusal, isNull);
    })
    ..define(
      'the current level lists the separate books {string} and {string}',
      (ctx, args) async {
        expect(
          [for (final i in await _level(LibraryWorld.of(ctx))) i.title],
          [args[0], args[1]],
        );
      },
    )
    ..define('each part keeps its own metadata', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        final books = (await _level(w)).cast<LibraryBook>();
        expect(
          [for (final b in books) (b.author, b.coverPath)],
          [('Ann', 'Covers/a.jpg'), ('Bob', 'Covers/b.jpg')],
        );
      } finally {
        await w.dispose();
      }
    });
}
