/// Step definitions for the `bookmarks` domain features. The add, note and
/// cascade steps (PLY-502) are real, on a library database with the playback
/// feature; every other step throws until the task named by its scenario's
/// `@wip` tag implements it.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/bookmark_test_world.dart';
import 'registry.dart';

/// 1:02:10 in milliseconds, the position the scenarios use.
const _at = 3730000;

/// 10:00, where the automatic bookmark of the conversion scenario sits.
const _tenMinutes = 600000;

final class _Scenario {
  _Scenario(this.world);

  static _Scenario of(ScenarioContext ctx) {
    final existing = ctx.state['bookmarkScenario'] as _Scenario?;
    if (existing != null) return existing;
    final world = BookmarkWorld.create();
    addTearDown(world.close);
    return ctx.state['bookmarkScenario'] = _Scenario(world);
  }

  final BookmarkWorld world;
  String? bookId;
  int position = _at;
  BookmarkAdded? added;
  Bookmark? first;

  /// The book of the scenario, created on first use.
  Future<String> book() async => bookId ??= await world.addBook('Dune');

  BookmarkService get service => world.service;
}

/// Registers the steps of `features/bookmarks` tagged `@domain`.
void registerBookmarksSteps(StepRegistry registry) {
  registry
    ..define('a book is at 1:02:10 in chapter 5', (ctx, args) async {
      final s = _Scenario.of(ctx);
      final id = await s.book();
      s.position = _at;
      // Chapter 5 of the six equal chapters of the 90 minute book.
      final chapter = (await s.world.repo.getBook(id))!.chapters[4];
      expect(chapter.startMs, lessThanOrEqualTo(_at));
      expect(chapter.endMs, greaterThan(_at));
    })
    ..define('the user taps add bookmark', (ctx, args) async {
      final s = _Scenario.of(ctx);
      s.added = await s.service.add(await s.book(), s.position);
    })
    ..define('a bookmark at 1:02:10 is saved and a confirmation appears', (
      ctx,
      args,
    ) async {
      final s = _Scenario.of(ctx);
      // The confirmation is shown when the add reports a new bookmark.
      expect(s.added!.created, isTrue);
      final saved = await s.service.list(await s.book());
      expect(saved.single.positionMs, _at);
      expect(saved.single.kind, BookmarkKind.manual);
      expect(saved.single.note, isNull);
      expect(saved.single, s.added!.bookmark);
    })
    ..define('the user adds a bookmark with the note {string}', (
      ctx,
      args,
    ) async {
      final s = _Scenario.of(ctx);
      s.added = await s.service.add(
        await s.book(),
        s.position,
        note: args[0]! as String,
      );
    })
    ..define('the bookmark is saved with that note', (ctx, args) async {
      final s = _Scenario.of(ctx);
      expect(s.added!.created, isTrue);
      final saved = await s.service.list(await s.book());
      expect(saved.single.note, 'Great quote');
      expect(saved.single.kind, BookmarkKind.manual);
    })
    ..define('a manual bookmark exists at 1:02:10', (ctx, args) async {
      final s = _Scenario.of(ctx);
      s.first = (await s.service.add(await s.book(), _at)).bookmark;
    })
    ..define('the user adds another at the same second', (ctx, args) async {
      final s = _Scenario.of(ctx);
      // 400 ms later is still second 1:02:10.
      s.added = await s.service.add(await s.book(), _at + 400);
    })
    ..define('no duplicate is created and the existing one is shown', (
      ctx,
      args,
    ) async {
      final s = _Scenario.of(ctx);
      expect(s.added!.created, isFalse);
      expect(s.added!.bookmark, s.first);
      expect(await s.service.count(await s.book()), 1);
    })
    ..define('an automatic bookmark', (ctx, args) async {
      final s = _Scenario.of(ctx);
      s.first = (await s.service.addAutomatic(
        await s.book(),
        _tenMinutes,
      )).bookmark;
      expect(s.first!.kind, BookmarkKind.automatic);
    })
    ..define('the user adds a note to it', (ctx, args) async {
      final s = _Scenario.of(ctx);
      s.first = await s.service.setNote(s.first!.id, 'Revisit');
    })
    ..define('it becomes a manual bookmark and is no longer pruned', (
      ctx,
      args,
    ) async {
      final s = _Scenario.of(ctx);
      final stored = (await s.service.get(s.first!.id))!;
      expect(stored.kind, BookmarkKind.manual);
      expect(stored.note, 'Revisit');
      // The cap prunes from the automatic bookmarks only.
      expect(
        await s.service.oldestAutomatic(await s.book(), limit: 20),
        isEmpty,
      );
    })
    ..define('a book with bookmarks', (ctx, args) async {
      final s = _Scenario.of(ctx);
      final id = await s.book();
      await s.service.add(id, _at, note: 'Great quote');
      await s.service.addAutomatic(id, _tenMinutes);
      expect(await s.service.count(id), 2);
      expect(await s.world.rowCount(), 2);
    })
    ..define('the book is deleted from the library', (ctx, args) async {
      final s = _Scenario.of(ctx);
      final result = await s.world.deleter.delete(await s.book());
      expect(result, isA<DeleteCompleted>());
    })
    ..define('its bookmarks no longer exist', (ctx, args) async {
      final s = _Scenario.of(ctx);
      expect(await s.service.list(await s.book()), isEmpty);
      expect(await s.world.rowCount(), 0);
    });

  for (final text in [
    // Automatic bookmarks (PLY-503).
    'automatic bookmark on play is enabled',
    'automatic bookmark on skip is enabled',
    'automatic bookmarks are off',
    'the user starts playback',
    'the user starts playback at 10:00',
    'the user scrubs from 10:00 to 50:00',
    'an automatic bookmark at 10:00 is added',
    'a book has 20 automatic bookmarks',
    'another is created',
    'the oldest automatic bookmark is removed and manual bookmarks are untouched',
    'no bookmark is created',
    // Backup and restore (PLY-508).
    'a backup with bookmarks for a book',
    'the backup is imported and the book exists',
    'the bookmarks are restored for that book',
    'a backup entry for a book that is marked {string}',
    'it is restored',
    'its bookmarks are restored with it',
  ]) {
    registry.define(text, (ctx, args) {
      throw UnimplementedError(text);
    });
  }
}
