/// Steps for the playback-positions and playback-state features, backed by
/// [ProgressStore] on the scenario's [LibraryWorld].
library;

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_repository_world.dart';
import 'playback_world.dart';
import 'registry.dart';

const _hourMs = 3600 * 1000;

/// Parses `1h 02m` and `10:00` (minutes:seconds, or h:mm:ss) to milliseconds.
int _parseDuration(String text) {
  final hm = RegExp(r'^(?:(\d+)h)?\s*(?:(\d+)m)?$').firstMatch(text.trim());
  if (hm != null && text.trim().isNotEmpty) {
    return ((int.tryParse(hm[1] ?? '') ?? 0) * 3600 +
            (int.tryParse(hm[2] ?? '') ?? 0) * 60) *
        1000;
  }
  final parts = text.split(':').map(int.parse).toList();
  return switch (parts.length) {
    2 => (parts[0] * 60 + parts[1]) * 1000,
    3 => (parts[0] * 3600 + parts[1] * 60 + parts[2]) * 1000,
    _ => throw ArgumentError.value(text, 'text', 'Not a duration'),
  };
}

Future<String> _createBook(
  LibraryWorld w,
  String title,
  int durationMs,
) async => (await w.repo.createBook(
  NewBook(
    title: title,
    files: [NewBookFile(relativePath: '$title.mp3', durationMs: durationMs)],
  ),
)).id;

/// Registers the progress steps.
void registerLibraryProgressSteps(StepRegistry registry) {
  registry.define('a position of {string} is recorded for a book', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    final id = await _createBook(w, 'Book', 2 * _hourMs);
    w.memo['bookId'] = id;
    w.memo['duration'] = 2 * _hourMs;
    w.memo['position'] = _parseDuration(args[0]! as String);
    await w.store.setPosition(id, w.memo['position']! as int);
  });

  registry.define(
    'after restart the book shows the matching progress percent',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        await w.relaunch();
        final progress = await w.store.getProgress(w.memo['bookId']! as String);
        final duration = w.memo['duration']! as int;
        expect(progress!.positionMs, w.memo['position']);
        // 1h 02m of 2h is 51.7%, shown as 52%.
        expect((progress.fraction(duration) * 100).round(), 52);
        expect(progress.fraction(duration), (3720000 / duration));
      } finally {
        await w.dispose();
      }
    },
  );

  registry.define(
    'a stored position exceeds the book duration, for example after a file was replaced',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final id = await _createBook(w, 'Replaced', _hourMs);
      w.memo['bookId'] = id;
      w.memo['duration'] = _hourMs;
      await w.db
          .into(w.db.progress)
          .insert(
            ProgressCompanion.insert(
              bookId: id,
              positionMs: const Value(5 * _hourMs),
            ),
          );
    },
  );

  registry.define('it is clamped to the duration', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      final id = w.memo['bookId']! as String;
      final duration = w.memo['duration']! as int;
      expect((await w.store.getProgress(id))!.positionMs, duration);
      // A new write beyond the end is clamped as it is stored.
      await w.store.setPosition(id, 9 * _hourMs);
      await w.store.flush();
      final row = await w.db.select(w.db.progress).getSingle();
      expect(row.positionMs, duration);
    } finally {
      await w.dispose();
    }
  });

  registry.define('positions are recorded every few seconds', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    final id = await _createBook(w, 'Long', 10 * _hourMs);
    w.memo['bookId'] = id;
    var writes = 0;
    final sub = w.db
        .tableUpdates(TableUpdateQuery.onTable(w.db.progress))
        .listen((_) => writes++);
    // Four updates a second for a minute of playback.
    const updates = 240;
    for (var i = 1; i <= updates; i++) {
      await w.store.setPosition(id, i * 250);
      w.timers.elapse(const Duration(milliseconds: 250));
      await Future<void>.delayed(Duration.zero);
    }
    await w.store.flush();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    w.memo['updates'] = updates;
    w.memo['writes'] = writes;
  });

  registry.define('the library list does not visibly stutter', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    try {
      final updates = w.memo['updates']! as int;
      final writes = w.memo['writes']! as int;
      // One write per two seconds of a 60 second stream, never one per update.
      expect(writes, lessThanOrEqualTo(31));
      expect(writes, lessThan(updates ~/ 4));
      final id = w.memo['bookId']! as String;
      expect((await w.store.getProgress(id))!.positionMs, updates * 250);
      final watch = Stopwatch()..start();
      await w.repo.listChildren(null);
      expect(
        watch.elapsed,
        lessThan(budget(const Duration(milliseconds: 250))),
      );
    } finally {
      await w.dispose();
    }
  });

  registry.define('book {string} was played after book {string}', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    final later = args[0]! as String;
    final earlier = args[1]! as String;
    final ids = <String, String>{
      for (final title in [earlier, later])
        title: await _createBook(w, title, _hourMs),
    };
    w.memo['ids'] = ids;
    w.now = DateTime(2026, 12, 9, 9);
    await w.store.recordPlayed(ids[earlier]!);
    w.now = DateTime(2026, 12, 9, 10);
    await w.store.recordPlayed(ids[later]!);
  });

  registry.define('the last played book is requested', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    w.memo['lastPlayed'] = await w.store.lastPlayedBook();
  });

  registry.define('book {string} is returned', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      final returned = w.memo['lastPlayed'] as LibraryBook?;
      expect(returned, isNotNull);
      expect(returned!.title, args[0]);
    } finally {
      await w.dispose();
    }
  });

  registry.define(
    'book {string} has speed {double} and was paused at {string} two hours ago',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final id = await _createBook(w, args[0]! as String, 2 * _hourMs);
      final base = w.now;
      w.memo
        ..['bookId'] = id
        ..['position'] = _parseDuration(args[2]! as String)
        ..['speed'] = args[1]
        ..['pausedAt'] = base.subtract(const Duration(hours: 2));
      await w.store.setPosition(id, w.memo['position']! as int);
      await w.store.setSpeed(id, args[1]! as double);
      w.now = w.memo['pausedAt']! as DateTime;
      await w.store.recordPause(id);
      w.now = base;
    },
  );

  registry.define('the app is restarted', (ctx, args) async {
    // A scenario that holds a persisted play queue restarts that (PLY-315).
    final restartQueue = ctx.state['restartQueue'] as Future<void> Function()?;
    if (restartQueue != null) return restartQueue();
    final playback = PlaybackWorld.existing(ctx);
    if (playback != null) {
      await playback.restart();
      return;
    }
    await LibraryWorld.of(ctx).relaunch();
  });

  registry.define('the speed and the pause time are still stored', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    try {
      final progress = await w.store.getProgress(w.memo['bookId']! as String);
      expect(progress!.speed, w.memo['speed']);
      expect(progress.lastPauseAt, w.memo['pausedAt']);
      expect(progress.positionMs, w.memo['position']);
    } finally {
      await w.dispose();
    }
  });

  registry.define('a book was marked finished at {string}', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    final id = await _createBook(w, 'Finished', 2 * _hourMs);
    w.memo['bookId'] = id;
    w.memo['position'] = _parseDuration(args[0]! as String);
    await w.store.setPosition(id, w.memo['position']! as int);
    await w.store.markFinished(id);
    expect((await w.store.getProgress(id))!.finished, isTrue);
  });

  registry.define('it is marked unfinished', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    await w.store.markUnfinished(w.memo['bookId']! as String);
  });

  registry.define('its position is {string} again', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      final progress = await w.store.getProgress(w.memo['bookId']! as String);
      expect(progress!.finished, isFalse);
      expect(progress.positionMs, _parseDuration(args[0]! as String));
    } finally {
      await w.dispose();
    }
  });

  // LIB-310: mark finished from the library.
  registry
    ..define('the library holds the book {string} at {int}% progress', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      final id = await _createBook(w, args[0]! as String, 2 * _hourMs);
      w.memo['book:${args[0]}'] = id;
      w.memo['duration'] = 2 * _hourMs;
      await w.store.setPosition(id, 2 * _hourMs * (args[1]! as int) ~/ 100);
      await w.store.flush();
    })
    ..define('the user marks the book {string} finished', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      await w.store.markFinished(w.memo['book:${args[0]}']! as String);
    })
    ..define('the book {string} shows {int}% progress', (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final progress = await w.store.getProgress(
        w.memo['book:${args[0]}']! as String,
      );
      expect(
        (progress!.fraction(w.memo['duration']! as int) * 100).round(),
        args[1],
      );
    })
    ..define('the book {string} is listed under the {string} filter', (
      ctx,
      args,
    ) async {
      final w = LibraryWorld.of(ctx);
      try {
        // The real Finished filter, applied by the paged query.
        expect(args[1], 'Finished');
        final listed = await w.repo.listChildrenSorted(
          null,
          LibrarySort.title,
          filter: LibraryStatusFilter.finished,
        );
        expect(
          [for (final i in listed) i.id],
          [w.memo['book:${args[0]}']! as String],
        );
      } finally {
        await w.dispose();
      }
    });
}
