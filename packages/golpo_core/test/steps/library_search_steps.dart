/// Real steps for the library search scenarios (LIB-309).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_repository_world.dart';
import 'registry.dart';

Future<List<LibrarySearchHit>> _search(LibraryWorld w, String query) =>
    w.repo.searchLibrary(query);

Future<void> _searchTyped(LibraryWorld w, String query) async {
  w.memo['search'] = await _search(w, query);
}

List<LibrarySearchHit> _hits(LibraryWorld w) =>
    w.memo['search']! as List<LibrarySearchHit>;

/// Registers the LIB-309 steps.
void registerLibrarySearchSteps(StepRegistry registry) {
  registry
    ..define(
      'the library has the book {string} in the folder path {string} and the '
      'book {string} in the root',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        String? parent;
        for (final name in (args[1]! as String).split(' / ')) {
          parent = (await w.repo.createFolder(
            title: name,
            parentId: parent,
          )).id;
        }
        await w.repo.createBook(
          NewBook(title: args[0]! as String, parentId: parent),
        );
        await w.repo.createBook(NewBook(title: args[2]! as String));
      },
    )
    ..define(
      'the library has the book {string} by {string} and the book {string} '
      'by {string}',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        for (var i = 0; i < 4; i += 2) {
          await w.repo.createBook(
            NewBook(title: args[i]! as String, author: args[i + 1]! as String),
          );
        }
      },
    )
    ..define('the user types {string} into the search', (ctx, args) async {
      await _searchTyped(LibraryWorld.of(ctx), args[0]! as String);
    })
    ..define(
      'the search lists the book {string} with the folder path {string}',
      (ctx, args) async {
        final hit = _hits(LibraryWorld.of(ctx))
            .singleWhere((h) => h.item.title == args[0]);
        expect(hit.pathLabel, args[1]);
      },
    )
    ..define('the search lists the book {string}', (ctx, args) async {
      expect([
        for (final h in _hits(LibraryWorld.of(ctx))) h.item.title,
      ], contains(args[0]));
    })
    ..define('the search does not list the book {string}', (ctx, args) async {
      expect([
        for (final h in _hits(LibraryWorld.of(ctx))) h.item.title,
      ], isNot(contains(args[0])));
    })
    ..define('searching {string} also lists the book {string}', (
      ctx,
      args,
    ) async {
      final hits = await _search(LibraryWorld.of(ctx), args[0]! as String);
      expect([for (final h in hits) h.item.title], contains(args[1]));
    });
}
