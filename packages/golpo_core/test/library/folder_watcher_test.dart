import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:test/test.dart';

/// Manual clock and timers: nothing here waits.
final class _Clock {
  DateTime now = DateTime.utc(2026, 12, 19);
  final List<_Timer> timers = [];

  Timer create(Duration delay, void Function() action) {
    final t = _Timer(now.add(delay), action);
    timers.add(t);
    return t;
  }

  /// Advances in [step]s, firing due timers and letting scans finish.
  Future<void> elapse(
    Duration by, {
    Duration step = const Duration(seconds: 1),
  }) async {
    var left = by;
    while (left > Duration.zero) {
      final d = left < step ? left : step;
      now = now.add(d);
      left -= d;
      for (final t in List.of(timers)) {
        if (t.active && !t.at.isAfter(now)) t.fire();
      }
      await pump();
    }
  }

  int get active => timers.where((t) => t.active).length;
}

Future<void> pump() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

final class _Timer implements Timer {
  _Timer(this.at, this.action);
  final DateTime at;
  final void Function() action;
  bool active = true;

  void fire() {
    active = false;
    action();
  }

  @override
  void cancel() => active = false;

  @override
  bool get isActive => active;

  @override
  int get tick => 0;
}

ImportSummary _imported(int count) => ImportSummary(
  imported: [
    for (var i = 0; i < count; i++)
      ImportedBookEntry(bookId: 'b$i', title: 't$i', requestIndex: i),
  ],
);

final class _Rig {
  _Rig({FakeWatchedFolder? folder, this.results})
    : folder = folder ?? FakeWatchedFolder() {
    watcher = FolderWatcher(
      folder: this.folder,
      importer: (requests) async {
        batches.add([for (final r in requests) r.sourcePaths.first]);
        final hook = results;
        return hook != null ? hook(requests) : _imported(requests.length);
      },
      now: () => clock.now,
      timers: clock.create,
    );
  }

  final FakeWatchedFolder folder;
  final _Clock clock = _Clock();
  final List<List<String>> batches = [];
  final ImportSummary Function(List<ImportRequest>)? results;
  late final FolderWatcher watcher;
  final List<ImportSummary> summaries = [];

  Future<void> start() async {
    watcher.summaries.listen(summaries.add);
    await watcher.start();
  }
}

void main() {
  const poll = Duration(seconds: 2);

  test('a closed-app file is imported at launch once it is stable', () async {
    final rig = _Rig();
    rig.folder.put('story.mp3', size: 100);
    await rig.start();
    expect(rig.batches, isEmpty, reason: 'first sight: stability unproven');
    await rig.clock.elapse(const Duration(seconds: 4));
    expect(rig.batches, [
      ['fake://story.mp3'],
    ]);
    expect(rig.folder.removed, ['story.mp3']);
    expect(rig.summaries.single.imported, hasLength(1));
  });

  test('a running app imports a new file within 5 seconds', () async {
    final rig = _Rig();
    await rig.start();
    rig.folder.put('story.mp3', size: 100);
    await rig.clock.elapse(const Duration(seconds: 5));
    expect(rig.batches, hasLength(1));
  });

  test('a growing file is left alone until it stops growing', () async {
    final rig = _Rig();
    await rig.start();
    for (var i = 1; i <= 5; i++) {
      rig.folder.put('story.mp3', size: i * 100);
      await rig.clock.elapse(poll);
    }
    expect(rig.batches, isEmpty);
    await rig.clock.elapse(const Duration(seconds: 5));
    expect(rig.batches, hasLength(1));
  });

  test('a file whose modified time keeps changing is not imported', () async {
    final rig = _Rig();
    await rig.start();
    for (var i = 1; i <= 4; i++) {
      rig.folder.put('story.mp3', size: 100, modifiedAtMs: i);
      await rig.clock.elapse(poll);
    }
    expect(rig.batches, isEmpty);
  });

  test(
    'imported files are not imported again; duplicates are remembered',
    () async {
      final folder = FakeWatchedFolder(removable: false);
      final rig = _Rig(folder: folder, results: (r) => _imported(r.length));
      folder.put('story.mp3', size: 100);
      await rig.start();
      await rig.clock.elapse(const Duration(seconds: 20));
      expect(rig.batches, hasLength(1), reason: 'not retried on every poll');
      // The file changes: it is a different file now.
      folder.put('story.mp3', size: 200);
      await rig.clock.elapse(const Duration(seconds: 6));
      expect(rig.batches, hasLength(2));
    },
  );

  test('non-audio and hidden files are never imported', () async {
    final rig = _Rig();
    rig.folder
      ..put('notes.txt', size: 5)
      ..put('.hidden.mp3', size: 5)
      ..put('book.mp3.crdownload', size: 5);
    await rig.start();
    await rig.clock.elapse(const Duration(seconds: 10));
    expect(rig.batches, isEmpty);
  });

  test('a rejected file is not retried until it changes', () async {
    final rig = _Rig(
      results: (r) => ImportSummary(
        rejected: [
          const RejectedFile(
            fileName: 'bad.mp3',
            reason: RejectionReason.unreadableAudio,
            requestIndex: 0,
          ),
        ],
      ),
    );
    rig.folder.put('bad.mp3', size: 100);
    await rig.start();
    await rig.clock.elapse(const Duration(seconds: 20));
    expect(rig.batches, hasLength(1));
    expect(rig.summaries.single.rejected, hasLength(1));
    rig.folder.put('bad.mp3', size: 101);
    await rig.clock.elapse(const Duration(seconds: 6));
    expect(rig.batches, hasLength(2));
  });

  test('a file that vanishes mid-scan is skipped quietly', () async {
    final rig = _Rig(
      results: (r) => ImportSummary(
        rejected: [
          const RejectedFile(
            fileName: 'gone.mp3',
            reason: RejectionReason.fileMissing,
            requestIndex: 0,
          ),
        ],
      ),
    );
    rig.folder.put('gone.mp3', size: 100);
    await rig.start();
    await rig.clock.elapse(const Duration(seconds: 4));
    expect(rig.batches, hasLength(1));
    expect(rig.summaries, isEmpty);
    rig.folder.remove('gone.mp3');
    await rig.clock.elapse(const Duration(seconds: 6));
    expect(rig.batches, hasLength(1));
  });

  test('polling stops in the background and resumes with a scan', () async {
    final rig = _Rig();
    await rig.start();
    final before = rig.folder.listings;
    rig.watcher.onBackground();
    await rig.clock.elapse(const Duration(seconds: 20));
    expect(rig.folder.listings, before);
    expect(rig.clock.active, 0);
    await rig.watcher.onForeground();
    expect(rig.folder.listings, before + 1);
    expect(rig.clock.active, 1);
  });

  test('scans never overlap', () async {
    final gate = Completer<void>();
    var running = 0;
    var maxRunning = 0;
    final clock = _Clock();
    final folder = FakeWatchedFolder()..put('a.mp3', size: 1);
    final watcher = FolderWatcher(
      folder: folder,
      importer: (r) async {
        running++;
        if (running > maxRunning) maxRunning = running;
        await gate.future;
        running--;
        return _imported(r.length);
      },
      now: () => clock.now,
      timers: clock.create,
    );
    unawaited(watcher.start());
    await clock.elapse(const Duration(seconds: 3));
    unawaited(watcher.scanNow());
    unawaited(watcher.scanNow());
    await clock.elapse(const Duration(seconds: 10));
    expect(maxRunning, 1);
    gate.complete();
    await pump();
  });

  test(
    'a revoked or missing folder stops polling until access returns',
    () async {
      final rig = _Rig();
      rig.folder.failure = const WatchedFolderException(
        WatchedFolderErrorKind.accessRevoked,
      );
      await rig.start();
      expect(rig.watcher.status, WatchedFolderStatus.unavailable);
      final listings = rig.folder.listings;
      await rig.clock.elapse(const Duration(seconds: 20));
      expect(rig.folder.listings, listings);
      expect(rig.summaries, isEmpty);
      rig.folder.failure = null;
      rig.folder.put('story.mp3', size: 10);
      await rig.watcher.accessMayHaveReturned();
      expect(rig.watcher.status, WatchedFolderStatus.watching);
      await rig.clock.elapse(const Duration(seconds: 6));
      expect(rig.batches, hasLength(1));
    },
  );

  test(
    'no folder chosen: nothing is scanned and nothing is reported',
    () async {
      final clock = _Clock();
      final watcher = FolderWatcher(
        importer: (r) async => fail('must not import'),
        now: () => clock.now,
        timers: clock.create,
      );
      final statuses = <WatchedFolderStatus>[];
      watcher.statuses.listen(statuses.add);
      await watcher.start();
      await clock.elapse(const Duration(seconds: 10));
      expect(watcher.status, WatchedFolderStatus.noFolder);
      expect(clock.active, 0);
    },
  );

  test('a rescan after restart imports nothing twice', () async {
    final folder = FakeWatchedFolder(removable: false);
    folder.put('story.mp3', size: 100);
    var calls = 0;
    // The real importer skips a known content hash as a duplicate.
    ImportSummary skipDup(List<ImportRequest> r) {
      calls++;
      return calls == 1
          ? _imported(1)
          : ImportSummary(
              skipped: [
                const SkippedItem(
                  fileName: 'story.mp3',
                  reason: 'duplicate',
                  requestIndex: 0,
                ),
              ],
            );
    }

    final first = _Rig(folder: folder, results: skipDup);
    await first.start();
    await first.clock.elapse(const Duration(seconds: 4));
    await first.watcher.dispose();
    final second = _Rig(folder: folder, results: skipDup);
    await second.start();
    await second.clock.elapse(const Duration(seconds: 30));
    expect(
      second.batches,
      hasLength(1),
      reason: 'skipped once, then remembered',
    );
    expect(second.summaries.single.imported, isEmpty);
  });
}
