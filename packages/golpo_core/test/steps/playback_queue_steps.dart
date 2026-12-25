/// Steps of `features/playback-engine/queue-and-autoplay.feature` and
/// `end-of-book.feature`.
library;

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

const _bookLength = Duration(minutes: 10);
const _tail = Duration(seconds: 2);

PlaybackWorld _w(ScenarioContext ctx) => PlaybackWorld.of(ctx);

/// Lets the engine's chained async work (end, mark finished, load, play) run.
Future<void> _settle(PlaybackWorld world) async {
  for (var i = 0; i < 5; i++) {
    await world.advance(Duration.zero);
  }
}

/// A folder of ten-minute books in this display order.
void _folder(PlaybackWorld world, List<String> ids) {
  world.defineBook(const [_bookLength], ids: ids);
  world.currentId = ids.first;
}

/// Loads [PlaybackWorld.currentId] and plays it from [_tail] before its end.
Future<void> _playNearEnd(PlaybackWorld world) async {
  if (world.maybeEngine == null) world.defineBook(const [_bookLength]);
  await world.engine.load(world.currentId);
  await world.engine.seek(_bookLength - _tail);
  await world.engine.play();
  await _settle(world);
  expect(world.state.status, PlaybackStatus.playing, reason: '${world.state}');
}

Future<void> _finishCurrent(PlaybackWorld world) async {
  await _playNearEnd(world);
  await world.advance(_tail * 2);
  await _settle(world);
}

void _expectStarted(PlaybackWorld world, String id) {
  expect(world.state.bookId, id);
  expect(world.state.status, PlaybackStatus.playing, reason: '${world.state}');
  expect(world.backend.status.isSounding, isTrue);
}

/// The persisted queue of a restart scenario: one library database that
/// outlives the "app" (a [PlayQueue] over it).
final class _Persisted {
  final db = LibraryDatabase(NativeDatabase.memory());
  late PlayQueue queue = PlayQueue(store: DriftPlayQueueStore(db));
  late final repo = DriftLibraryRepository(db);

  Future<void> book(String id) async {
    await repo.createBook(
      NewBook(
        id: id,
        title: id,
        contentHash: 'hash-$id',
        files: [
          NewBookFile(relativePath: '$id.mp3', sizeBytes: 1, durationMs: 1000),
        ],
      ),
    );
  }
}

_Persisted _persisted(ScenarioContext ctx) =>
    (ctx.state['persistedQueue'] ??= _Persisted()) as _Persisted;

/// The restart of a persisted queue, found by the shared "the app is
/// restarted" step: the queue is dropped and a new one restores from the
/// database.
Future<void> _restartQueue(ScenarioContext ctx) async {
  final p = _persisted(ctx);
  await p.queue.saved;
  await p.queue.dispose();
  p.queue = PlayQueue(store: DriftPlayQueueStore(p.db));
  await p.queue.restore();
}

/// Registers the queue, auto-play and end-of-book steps.
void registerPlaybackQueueSteps(StepRegistry registry) {
  registry
    ..given('a folder with books {int} to {int}', (ctx, args) {
      final last = args[1]! as int;
      _folder(_w(ctx), [for (var i = args[0]! as int; i <= last; i++) 'b$i']);
    })
    ..given('auto-play is on', (ctx, args) async {
      await _w(ctx).settings.setAutoPlayNext(on: true);
    })
    ..given('auto-play is off', (ctx, args) async {
      await _w(ctx).settings.setAutoPlayNext(on: false);
    })
    ..given('book {int} is reaching its end', (ctx, args) async {
      final world = _w(ctx);
      // Book 2 was heard for three minutes before.
      await world.store.savePosition(
        'b2',
        const Duration(minutes: 3).inMilliseconds,
      );
      await world.store.flush();
      world.currentId = 'b${args[0]}';
      await _playNearEnd(world);
    })
    ..given('book {string} is queued', (ctx, args) {
      _w(ctx).queue.add(args[0]! as String);
    })
    ..given('a next book exists in the folder', (ctx, args) {
      _folder(_w(ctx), ['book', 'next', 'X']);
    })
    ..given(
      'a folder displayed in manual order as books {string}, {string}, '
      '{string}',
      (ctx, args) => _folder(_w(ctx), [for (final a in args) a! as String]),
    )
    ..given('the finished book is the last in its folder', (ctx, args) {
      _folder(_w(ctx), ['first', 'last']);
      _w(ctx).currentId = 'last';
    })
    ..given(
      'books {string}, {string} and {string} are queued in that order and '
      '{string} is moved to the front',
      (ctx, args) async {
        final p = _persisted(ctx);
        ctx.state['restartQueue'] = () => _restartQueue(ctx);
        await p.queue.restore();
        for (final a in args.take(3)) {
          await p.book(a! as String);
          p.queue.add(a as String);
        }
        final from = p.queue.ids.indexOf(args[3]! as String);
        p.queue.move(from, 0);
        await p.queue.saved;
      },
    )
    ..given(
      'books {string}, {string} and {string} are queued and book {string} is '
      'deleted from the library',
      (ctx, args) async {
        final p = _persisted(ctx);
        ctx.state['restartQueue'] = () => _restartQueue(ctx);
        await p.queue.restore();
        for (final a in args.take(3)) {
          await p.book(a! as String);
          p.queue.add(a as String);
        }
        await p.queue.saved;
        await p.repo.delete(args[3]! as String);
      },
    )
    ..then('the queue holds {string}, {string} and {string} in that order', (
      ctx,
      args,
    ) {
      expect(_persisted(ctx).queue.ids, [for (final a in args) a! as String]);
    })
    ..then('the queue holds {string} and {string} in that order', (ctx, args) {
      expect(_persisted(ctx).queue.ids, [for (final a in args) a! as String]);
    })
    ..given('the queue is empty', (ctx, args) {
      expect(_w(ctx).queue.isEmpty, isTrue);
    })
    ..when('book {int} finishes', (ctx, args) async {
      final world = _w(ctx);
      await world.advance(_tail * 2);
      await _settle(world);
    })
    ..when('book {string} finishes', (ctx, args) async {
      final world = _w(ctx)..currentId = args[0]! as String;
      await _finishCurrent(world);
    })
    ..when('the current book finishes', (ctx, args) async {
      await _finishCurrent(_w(ctx));
    })
    ..when('a book finishes', (ctx, args) async {
      final world = _w(ctx);
      if (world.maybeEngine == null) _folder(world, ['book', 'next']);
      await _finishCurrent(world);
    })
    ..then('book {int} starts from its saved position', (ctx, args) {
      final world = _w(ctx);
      _expectStarted(world, 'b${args[0]}');
      expect(world.state.position, const Duration(minutes: 3));
    })
    ..then('book {string} starts', (ctx, args) {
      _expectStarted(_w(ctx), args[0]! as String);
    })
    ..then('no other book starts', (ctx, args) {
      final world = _w(ctx);
      expect(world.state.bookId, world.currentId);
      expect(world.backend.status.playing, isFalse);
    })
    ..given('playback is within the last chapter', (ctx, args) async {
      final world = _w(ctx)
        ..defineBook(
          const [Duration(minutes: 30)],
          chapters: [
            for (var i = 0; i < 3; i++)
              PlayableChapter(
                index: i,
                title: 'Chapter ${i + 1}',
                start: Duration(minutes: 10 * i),
                end: Duration(minutes: 10 * (i + 1)),
              ),
          ],
        );
      await world.engine.load(world.currentId);
      await world.engine.seek(const Duration(minutes: 25));
      await world.engine.play();
      await _settle(world);
      expect(world.state.chapterIndex, 2);
      expect(world.state.status, PlaybackStatus.playing);
    })
    ..when('the end is reached with no next book', (ctx, args) async {
      final world = _w(ctx);
      await world.advance(const Duration(minutes: 5));
      await _settle(world);
    })
    ..then('the book is marked finished', (ctx, args) async {
      final world = _w(ctx);
      final saved = await world.store.load(world.currentId);
      expect(saved!.finished, isTrue);
      expect(world.state.position, world.state.total);
    })
    ..given('a finished book', (ctx, args) async {
      final world = _w(ctx)..ensureBook();
      await world.store.markFinished(world.currentId);
    })
    ..then('the book is no longer marked finished', (ctx, args) async {
      final world = _w(ctx);
      final saved = await world.store.load(world.currentId);
      expect(saved!.finished, isFalse);
    });
}
