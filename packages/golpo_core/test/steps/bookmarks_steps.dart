/// Step definitions for the `bookmarks` domain features. The add, note and
/// cascade steps (PLY-502) are real, on a library database with the playback
/// feature; every other step throws until the task named by its scenario's
/// `@wip` tag implements it.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/bookmark_test_world.dart';
import '../support/playback_backup_device.dart';
import 'playback_world.dart';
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

  _registerAutomatic(registry);

  _registerBackup(registry);
}

const _tenMin = Duration(minutes: 10);
const _fiftyMin = Duration(minutes: 50);

/// The automatic bookmark steps (PLY-503): a real engine with a bookmark
/// service on the in-memory store, so the engine's hooks and the cap run as
/// in the app.
void _registerAutomatic(StepRegistry registry) {
  registry
    ..define('automatic bookmark on play is enabled', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      // The other switch is off, so the scenario sees only this behaviour.
      await w.settings.setAutoBookmarkOnPlay(on: true);
      await w.settings.setAutoBookmarkOnSkip(on: false);
    })
    ..define('automatic bookmark on skip is enabled', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      await w.settings.setAutoBookmarkOnPlay(on: false);
      await w.settings.setAutoBookmarkOnSkip(on: true);
    })
    ..define('automatic bookmarks are off', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      await w.settings.setAutoBookmarkOnPlay(on: false);
      await w.settings.setAutoBookmarkOnSkip(on: false);
    })
    ..define('the user starts playback at 10:00', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      await w.seek(_tenMin);
      await w.play();
      expect(w.state.isPlaying, isTrue);
    })
    ..define('the user starts playback', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      await w.play();
      expect(w.state.isPlaying, isTrue);
    })
    ..define('the user scrubs from 10:00 to 50:00', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      // Getting to 10:00 is not under test: the switch is off meanwhile.
      await w.settings.setAutoBookmarkOnSkip(on: false);
      await w.seek(_tenMin);
      await w.settings.setAutoBookmarkOnSkip(on: true);
      expect(await w.bookmarks.count(PlaybackWorld.bookId), 0);
      await w.seek(_fiftyMin);
    })
    ..define('an automatic bookmark at 10:00 is added', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      final saved = await w.bookmarks.list(PlaybackWorld.bookId);
      expect(saved, hasLength(1));
      expect(saved.single.kind, BookmarkKind.automatic);
      expect(saved.single.positionMs, _tenMin.inMilliseconds);
      expect(saved.single.note, isNull);
    })
    ..define('a book has 20 automatic bookmarks', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      // One manual bookmark that no cap may touch, then 20 automatic ones a
      // minute apart, oldest first.
      await w.bookmarks.add(PlaybackWorld.bookId, 5000, note: 'Keep');
      for (var i = 0; i < BookmarkService.maxAutomatic; i++) {
        w.clock.advance(const Duration(minutes: 1));
        await w.bookmarks.addAutomatic(
          PlaybackWorld.bookId,
          (i + 1) * 60000 + 100000,
        );
      }
      expect(
        await w.bookmarks.count(
          PlaybackWorld.bookId,
          kind: BookmarkKind.automatic,
        ),
        BookmarkService.maxAutomatic,
      );
    })
    ..define('another is created', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      w.clock.advance(const Duration(minutes: 1));
      final added = await w.bookmarks.addAutomatic(
        PlaybackWorld.bookId,
        3000000,
      );
      expect(added.created, isTrue);
    })
    ..define(
      'the oldest automatic bookmark is removed and manual bookmarks are untouched',
      (ctx, args) async {
        final w = PlaybackWorld.of(ctx);
        final all = await w.bookmarks.list(PlaybackWorld.bookId);
        final automatic = [
          for (final b in all)
            if (!b.isManual) b.positionMs,
        ];
        expect(automatic, hasLength(BookmarkService.maxAutomatic));
        // The first one (160000 ms) is gone; the newest one is there.
        expect(automatic, isNot(contains(160000)));
        expect(automatic, contains(220000));
        expect(automatic, contains(3000000));
        final manual = all.where((b) => b.isManual).toList();
        expect(manual, hasLength(1));
        expect(manual.single.note, 'Keep');
        expect(manual.single.positionMs, 5000);
      },
    )
    ..define('no bookmark is created', (ctx, args) async {
      final w = PlaybackWorld.of(ctx);
      expect(await w.bookmarks.count(PlaybackWorld.bookId), 0);
    });
}

/// The backup and restore steps (PLY-508): a source device exports a backup,
/// the scenario's second device imports it.
final class _Backup {
  final PlaybackBackupDevice source = PlaybackBackupDevice();
  final PlaybackBackupDevice target = PlaybackBackupDevice();
  BackupImported? result;

  static _Backup of(ScenarioContext ctx) {
    final existing = ctx.state['bookmarkBackup'] as _Backup?;
    if (existing != null) return existing;
    final s = _Backup();
    addTearDown(() async {
      await s.source.close();
      await s.target.close();
    });
    return ctx.state['bookmarkBackup'] = s;
  }
}

void _registerBackup(StepRegistry registry) {
  registry
    ..define('a backup with bookmarks for a book', (ctx, args) async {
      final s = _Backup.of(ctx);
      await s.source.book('dune');
      await s.source.mark('dune', _at, note: 'Great quote');
      await s.source.mark('dune', _tenMinutes, kind: BookmarkKind.automatic);
    })
    ..define('the backup is imported and the book exists', (ctx, args) async {
      final s = _Backup.of(ctx);
      s.target.addAudio('dune'); // the book's file is on this device
      s.result = await s.target.import(
        await s.source.export(),
        BackupImportMode.merge,
      );
      expect(s.result!.reconnectedBookIds, ['dune']);
    })
    ..define('the bookmarks are restored for that book', (ctx, args) async {
      final s = _Backup.of(ctx);
      expect(await s.target.marks('dune'), [
        '$_tenMinutes/automatic/-',
        '$_at/manual/Great quote',
      ]);
    })
    ..define('a backup entry for a book that is marked {string}', (
      ctx,
      args,
    ) async {
      expect(args[0], 'File missing');
      final s = _Backup.of(ctx);
      await s.source.book('lost');
      await s.source.mark('lost', _at, note: 'Great quote');
    })
    ..define('it is restored', (ctx, args) async {
      final s = _Backup.of(ctx);
      // The new device has the library data but not the audio file.
      s.result = await s.target.import(
        await s.source.export(),
        BackupImportMode.merge,
      );
      expect(s.result!.missingBookIds, ['lost']);
    })
    ..define('its bookmarks are restored with it', (ctx, args) async {
      final s = _Backup.of(ctx);
      expect(await s.target.marks('lost'), ['$_at/manual/Great quote']);
    });
}
