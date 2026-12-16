/// Real steps for the delete scenarios (LIB-312), on [DeleteWorld]: a library
/// database, an in-memory file system and a recording player.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/delete_test_world.dart';
import 'library_link_steps.dart'
    show LinkReplaceState, linkReplaceKey, linkReplaceUri;
import 'library_repository_world.dart';
import 'registry.dart';

class _Scenario {
  _Scenario(this.world);

  static Future<_Scenario> of(ScenarioContext ctx) async =>
      (ctx.state['deleteScenario'] ??= _Scenario(await DeleteWorld.create()))
          as _Scenario;

  final DeleteWorld world;
  final Map<String, LibraryBook> books = {};
  final Map<String, LibraryFolder> folders = {};
  DeleteResult? result;

  LibraryBook book(String title) => books[title]!;
}

/// The delete world and the books of the scenario by title, shared with the
/// edit steps (LIB-311), which start from the same "holds the book" step.
Future<({DeleteWorld world, Map<String, LibraryBook> books})> libraryScenarioOf(
  ScenarioContext ctx,
) async {
  final s = await _Scenario.of(ctx);
  return (world: s.world, books: s.books);
}

/// Registers the LIB-312 domain steps.
void registerLibraryDeleteSteps(StepRegistry registry) {
  registry
    ..define('the library holds the book {string} with an audio file', (
      ctx,
      args,
    ) async {
      final s = await _Scenario.of(ctx);
      s.books[args[0]! as String] = await s.world.addBook(args[0]! as String);
    })
    ..define(
      'the library holds the book {string} with progress, a bookmark and an audio file',
      (ctx, args) async {
        final s = await _Scenario.of(ctx);
        final book = await s.world.addBook(args[0]! as String);
        s.books[book.title] = book;
        expect(await s.world.count('progress'), 1);
        expect(await s.world.count('sample_notes'), 1);
      },
    )
    ..define(
      'the library holds the book {string} with an audio file that cannot be removed',
      (ctx, args) async {
        final s = await _Scenario.of(ctx);
        final book = await s.world.addBook(args[0]! as String);
        s.books[book.title] = book;
        s.world.fs.failDeleteContaining.add('Books/${book.id}');
      },
    )
    ..define(
      'the library holds the book {string} linked to the document {string} with progress and a bookmark',
      (ctx, args) async {
        final s = await _Scenario.of(ctx);
        final book = await s.world.addLinkedBook(
          args[0]! as String,
          args[1]! as String,
        );
        s.books[book.title] = book;
        expect(await s.world.count('progress'), 1);
        expect(await s.world.count('sample_notes'), 1);
      },
    )
    ..define(
      'the library folder {string} holds the copied book {string} and the book {string} linked to the document {string}',
      (ctx, args) async {
        final s = await _Scenario.of(ctx);
        final folder = await s.world.repo.createFolder(
          title: args[0]! as String,
        );
        s.folders[folder.title] = folder;
        final copied = await s.world.addBook(
          args[1]! as String,
          parentId: folder.id,
        );
        s.books[copied.title] = copied;
        final linked = await s.world.addLinkedBook(
          args[2]! as String,
          args[3]! as String,
          parentId: folder.id,
        );
        s.books[linked.title] = linked;
      },
    )
    ..define('the user deletes the folder {string} and confirms', (
      ctx,
      args,
    ) async {
      final s = await _Scenario.of(ctx);
      s.result = await s.world.deleter.delete(s.folders[args[0]]!.id);
    })
    ..define('the audio file of {string} is removed from the device', (
      ctx,
      args,
    ) async {
      final s = await _Scenario.of(ctx);
      final id = s.book(args[0]! as String).id;
      expect(s.result, isA<DeleteCompleted>());
      expect(s.world.hasFilesUnder('Books/$id'), isFalse);
    })
    ..define('the access to {string} is released', (ctx, args) async {
      final replace = ctx.state[linkReplaceKey];
      if (replace is LinkReplaceState) {
        // "Replace a linked book" shares this step with the delete scenarios.
        expect(
          replace.grantsAfter,
          isNot(contains(linkReplaceUri(args[0]! as String))),
        );
        return;
      }
      final s = await _Scenario.of(ctx);
      final grants = await s.world.documents.persistedGrants();
      expect([for (final g in grants) g.uri], isNot(contains(args[0])));
    })
    ..define('the document {string} still exists', (ctx, args) async {
      final replace = ctx.state[linkReplaceKey];
      if (replace is LinkReplaceState) {
        try {
          expect(
            replace.documentsAfter,
            contains(linkReplaceUri(args[0]! as String)),
          );
        } finally {
          replace.dispose();
          await LibraryWorld.of(ctx).dispose();
        }
        return;
      }
      final s = await _Scenario.of(ctx);
      try {
        // Reading needs a grant, so look at the document, not the access.
        expect(s.world.documents.hasDocument(args[0]! as String), isTrue);
      } finally {
        await s.world.close();
      }
    })
    ..define('the book {string} is loaded in the player', (ctx, args) async {
      // The player is the recording launcher: it unloads whatever it is told
      // to, and does nothing for books that are not loaded. Loaded means the
      // book is one the library holds.
      final s = await _Scenario.of(ctx);
      expect(s.books, contains(args[0]));
    })
    ..define('the user deletes the book {string} and confirms', (
      ctx,
      args,
    ) async {
      final s = await _Scenario.of(ctx);
      s.result = await s.world.deleter.delete(s.book(args[0]! as String).id);
    })
    ..define('the book {string} is no longer in the library', (
      ctx,
      args,
    ) async {
      final s = await _Scenario.of(ctx);
      expect(await s.world.repo.getItem(s.book(args[0]! as String).id), isNull);
      expect(s.result, isA<DeleteCompleted>());
    })
    ..define('its progress and bookmark are removed', (ctx, args) async {
      final s = await _Scenario.of(ctx);
      expect(await s.world.count('progress'), 0);
      expect(await s.world.count('sample_notes'), 0);
    })
    ..define('its audio file is removed from the device', (ctx, args) async {
      final s = await _Scenario.of(ctx);
      try {
        expect(s.world.hasFilesUnder('Books'), isFalse);
        expect(s.world.hasFilesUnder('Covers'), isFalse);
      } finally {
        await s.world.close();
      }
    })
    ..define(
      'playback stops and the player unloads the book before its audio file is removed',
      (ctx, args) async {
        final s = await _Scenario.of(ctx);
        try {
          final events = s.world.events;
          final book = s.books.values.single;
          expect(events, isNotEmpty);
          expect(events.first, 'unload ${book.id}');
          expect(events.skip(1), isNotEmpty);
          expect(events.skip(1).every((e) => e.startsWith('delete ')), isTrue);
          expect(s.world.hasFilesUnder('Books'), isFalse);
        } finally {
          await s.world.close();
        }
      },
    )
    ..define('the book {string} is still in the library', (ctx, args) async {
      final s = await _Scenario.of(ctx);
      expect(
        await s.world.repo.getItem(s.book(args[0]! as String).id),
        isNotNull,
      );
    })
    ..define('an error naming {string} is reported', (ctx, args) async {
      final s = await _Scenario.of(ctx);
      try {
        expect(s.result, isA<DeleteFailed>());
        expect((s.result! as DeleteFailed).bookTitle, args[0]);
      } finally {
        await s.world.close();
      }
    });
}
