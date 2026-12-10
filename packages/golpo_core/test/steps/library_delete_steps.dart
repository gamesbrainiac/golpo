/// Real steps for the delete scenarios (LIB-312), on [DeleteWorld]: a library
/// database, an in-memory file system and a recording player.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/delete_test_world.dart';
import 'registry.dart';

class _Scenario {
  _Scenario(this.world);

  static Future<_Scenario> of(ScenarioContext ctx) async =>
      (ctx.state['deleteScenario'] ??= _Scenario(await DeleteWorld.create()))
          as _Scenario;

  final DeleteWorld world;
  final Map<String, LibraryBook> books = {};
  DeleteResult? result;

  LibraryBook book(String title) => books[title]!;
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
