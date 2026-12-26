// Shared by the Downloads tab test and the downloads-tab-content steps (task
// 3.19 of add-search-and-downloads): a fake DownloadsController the scenario
// scripts, a fake clock for the throttle and the time-left estimate, and a
// helper that pumps the real app on the Downloads tab.
import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/features/library/library_storage_screen.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_book_source.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';

import 'shell_harness.dart';

/// A scripted [DownloadsController]: the queue is whatever the scenario set,
/// and every action is recorded.
class FakeDownloadsController implements DownloadsController {
  final _changes = StreamController<List<DownloadItem>>.broadcast(sync: true);
  List<DownloadItem> _items = const [];

  /// The actions called, as `action:entryId`.
  final calls = <String>[];

  /// When set, actions wait for it (to test a double tap).
  Completer<void>? hold;

  List<DownloadItem> get current => _items;

  /// Replaces the queue and tells the listeners.
  void set(List<DownloadItem> items) {
    _items = List.unmodifiable(items);
    _changes.add(_items);
  }

  @override
  Stream<List<DownloadItem>> get items => Stream.multi((out) {
    out.add(_items);
    final sub = _changes.stream.listen(out.add);
    out.onCancel = sub.cancel;
  });

  Future<void> _record(String call) async {
    calls.add(call);
    await hold?.future;
  }

  @override
  Future<void> pause(String entryId) => _record('pause:$entryId');

  @override
  Future<void> resume(String entryId) => _record('resume:$entryId');

  @override
  Future<void> retry(String entryId) => _record('retry:$entryId');

  @override
  Future<void> recheckStorage() async {
    rechecks++;
    await hold?.future;
  }

  /// How many times free space was asked to be read again (kept out of
  /// [calls]: the tab asks by itself when it is shown).
  int rechecks = 0;

  /// The entry id of the last [cancel].
  String? cancelledId;

  @override
  Future<void> cancel(String entryId) async {
    cancelledId = entryId;
    await _record('cancel:$entryId');
    set([
      for (final i in _items)
        if (i.id != entryId) i,
    ]);
  }

  /// What [inProgressCount] answers, by plugin id.
  final inProgress = <String, int>{};

  @override
  Future<int> inProgressCount(String pluginId) async =>
      inProgress[pluginId] ?? 0;

  @override
  Future<int> cancelAllForPlugin(String pluginId) async {
    calls.add('cancelAll:$pluginId');
    final n = inProgress.remove(pluginId) ?? 0;
    return n;
  }

  @override
  Future<int> resumeAfterSignIn(String pluginId) async {
    await _record('resume-after-sign-in:$pluginId');
    var n = 0;
    set([
      for (final i in _items)
        if (i.entry.pluginId == pluginId &&
            i.entry.state == DownloadEntryState.needsAttention &&
            i.entry.attentionFix == DownloadManager.signInFix)
          () {
            n++;
            return DownloadItem(
              entry: _withState(i.entry, DownloadEntryState.active),
              bytesDone: i.bytesDone,
              totalBytes: i.totalBytes,
              sampledAt: i.sampledAt,
              sourceName: i.sourceName,
            );
          }()
        else
          i,
    ]);
    return n;
  }

  static DownloadEntry _withState(DownloadEntry e, DownloadEntryState state) =>
      DownloadEntry(
        id: e.id,
        kind: e.kind,
        bookId: e.bookId,
        pluginId: e.pluginId,
        itemId: e.itemId,
        title: e.title,
        state: state,
        queueOrder: e.queueOrder,
        cellularOnce: false,
        enqueuedAt: e.enqueuedAt,
        updatedAt: e.updatedAt,
      );

  @override
  Future<void> downloadNowOnCellular(String entryId) =>
      _record('cellular:$entryId');

  @override
  Future<void> clearFinished(String entryId) async {
    await _record('clear:$entryId');
    set([
      for (final i in _items)
        if (i.id != entryId) i,
    ]);
  }

  @override
  Future<void> openInLibrary(String bookId) => _record('open:$bookId');

  /// The footer's in-progress bytes just before a delete (for the drop).
  int inProgressBeforeDelete = 0;

  /// Bytes of finished downloaded books, and the free space (null: unknown).
  int downloadedBytes = 0;
  int? freeBytes = 12000000000;

  /// The footer's figures: the partial bytes of every entry not finished,
  /// with the scenario's finished bytes and free space. Sent with every
  /// change of the queue.
  @override
  Stream<DownloadStorageSummary> get storage => items.map(
    (items) => DownloadStorageSummary(
      inProgressBytes: [
        for (final i in items)
          if (i.entry.state != DownloadEntryState.finished) i.bytesDone,
      ].fold(0, (a, b) => a + b),
      downloadedBytes: downloadedBytes,
      freeBytes: freeBytes,
    ),
  );
}

/// What the Downloads scenarios share: the fake controller and clock.
class DownloadsScenario {
  final controller = FakeDownloadsController();
  final clock = FakeClock();
  int _n = 0;

  /// What the scripted plugin sign-in answers (true: signed in).
  bool signInResult = true;

  /// When set, the scripted sign-in waits for it (a double tap).
  Completer<bool>? signInGate;

  /// The plugin ids sign-in was started for.
  final signIns = <String>[];

  /// How many times "Manage storage" went to the storage fallback.
  int manageStorageOpened = 0;

  Future<bool> signIn(String pluginId) async {
    signIns.add(pluginId);
    final gate = signInGate;
    return gate == null ? signInResult : gate.future;
  }

  /// The title the scenario is about.
  String? titleOnScreen;

  /// The semantics nodes of the controls a screen reader focused.
  List<SemanticsNode> controlNodes = const [];

  /// What the player opens books from, when the scenario plays one (the
  /// app's own source otherwise).
  FakeBookSource? bookSource;

  /// What the scenario does once the tab is open (streaming bytes).
  final afterOpen = <Future<void> Function(WidgetTester)>[];

  /// How many times the tab was given new rows since [countVisibleUpdates].
  int visibleUpdates = 0;

  /// Starts counting the rows the tab is given to draw.
  void countVisibleUpdates(WidgetTester tester) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DownloadsScreen)),
    );
    visibleUpdates = 0;
    final sub = container.listen(downloadRowsProvider, (_, _) {
      visibleUpdates++;
    });
    addTearDown(sub.close);
  }

  /// An item of the queue. [percent] of [totalMb] megabytes (decimal) is done.
  DownloadItem item(
    String title, {
    DownloadEntryState state = DownloadEntryState.active,
    int percent = 0,
    int totalMb = 300,
    String? reason,
    String? errorCode,
    DownloadKind kind = DownloadKind.audiobook,
    String? source = 'LibriVox',
    int? bytesDone,
    String? fix,
    String? message,
    StorageShortfall? shortfall,
    String pluginId = 'librivox',
    String? itemId,
    bool firstFileComplete = false,
    int filesDone = 0,
    String? targetBookId,
    String? metadataJson,
    int? totalBytes,
    DownloadPhase phase = DownloadPhase.transferring,
  }) {
    final n = _n++;
    final total = totalMb * 1000000;
    return DownloadItem(
      entry: DownloadEntry(
        id: 'e$n',
        kind: kind,
        bookId: 'b$n',
        targetBookId: targetBookId,
        metadataJson: metadataJson,
        pluginId: pluginId,
        itemId: itemId ?? 'i$n',
        title: title,
        state: state,
        stateReason: reason,
        attentionFix: fix,
        queueOrder: n,
        cellularOnce: false,
        enqueuedAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026, 1, 1, 0, n),
        finishedAt: state == DownloadEntryState.finished
            ? DateTime.utc(2026, 1, 1, 0, n)
            : null,
      ),
      bytesDone: bytesDone ?? total * percent ~/ 100,
      totalBytes: totalBytes ?? total,
      phase: phase,
      sampledAt: clock.now(),
      sourceName: source,
      errorCode: errorCode,
      pluginMessage: message,
      shortfall: shortfall,
      firstFileComplete: firstFileComplete,
      filesDone: filesDone,
    );
  }

  /// [base] (same entry id) in another [state].
  DownloadItem inState(DownloadItem base, DownloadEntryState state) {
    final e = base.entry;
    return DownloadItem(
      entry: DownloadEntry(
        id: e.id,
        kind: e.kind,
        bookId: e.bookId,
        pluginId: e.pluginId,
        itemId: e.itemId,
        title: e.title,
        state: state,
        queueOrder: e.queueOrder,
        cellularOnce: false,
        enqueuedAt: e.enqueuedAt,
        updatedAt: e.updatedAt,
      ),
      bytesDone: base.bytesDone,
      totalBytes: base.totalBytes,
      sampledAt: clock.now(),
      sourceName: base.sourceName,
      firstFileComplete: base.firstFileComplete,
      filesDone: base.filesDone,
    );
  }

  /// [base] read again at the clock's time with [bytesDone].
  DownloadItem moved(DownloadItem base, int bytesDone, {int? filesDone}) =>
      DownloadItem(
        entry: base.entry,
        bytesDone: bytesDone,
        totalBytes: base.totalBytes,
        sampledAt: clock.now(),
        sourceName: base.sourceName,
        errorCode: base.errorCode,
        pluginMessage: base.pluginMessage,
        shortfall: base.shortfall,
        firstFileComplete: base.firstFileComplete,
        filesDone: filesDone ?? base.filesDone,
      );

  /// Streams [base] for [seconds] one second at a time at [bytesPerSecond],
  /// ending at [base]'s own byte count, pumping a frame after each second.
  Future<void> stream(
    WidgetTester tester,
    DownloadItem base, {
    required int seconds,
    required int bytesPerSecond,
  }) async {
    final start = base.bytesDone - seconds * bytesPerSecond;
    for (var s = 0; s <= seconds; s++) {
      controller.set([moved(base, start + s * bytesPerSecond)]);
      await tester.pump();
      if (s < seconds) {
        clock.advance(const Duration(seconds: 1));
        await tester.pump();
      }
    }
    // Let the throttle show the last value.
    clock.advance(DownloadsPolicy.progressInterval);
    await tester.pump();
  }
}

DownloadsScenario? _scenario;

/// The scenario of the current test; reset after it.
DownloadsScenario get downloadsScenario {
  if (_scenario == null) {
    _scenario = DownloadsScenario();
    addTearDown(() => _scenario = null);
  }
  return _scenario!;
}

/// Pumps the real app on the Downloads tab over the scenario's controller and
/// clock.
Future<void> openDownloadsTab(
  WidgetTester tester, {
  List<Override> extraOverrides = const [],
}) async {
  if (golpoAppPumped) return;
  final s = downloadsScenario;
  await pumpGolpoApp(
    tester,
    location: AppRoutes.downloads,
    overrides: [
      ...extraOverrides,
      downloadsControllerProvider.overrideWithValue(s.controller),
      downloadsClockProvider.overrideWithValue(s.clock),
      downloadsSignInProvider.overrideWithValue(s.signIn),
      if (s.bookSource != null)
        bookSourceProvider.overrideWith((ref) async => s.bookSource!),
      downloadsManageStorageProvider.overrideWithValue((context) {
        s.manageStorageOpened++;
        context.go(AppRoutes.libraryStorage);
      }),
      libraryStorageViewProvider.overrideWith(
        (ref) async => const LibraryStorageView(
          summary: StorageSummary(
            golpoBytes: 0,
            linkedBytes: 0,
            copiedBookCount: 0,
            linkedBookCount: 0,
          ),
          books: [],
        ),
      ),
    ],
  );
  for (final step in [...s.afterOpen]) {
    await step(tester);
  }
}

/// One item of a scripted queue, built when the scenario seeds it.
typedef DownloadItemSpec = DownloadItem Function(DownloadsScenario s);
