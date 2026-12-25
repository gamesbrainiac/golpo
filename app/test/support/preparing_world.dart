// Shared by the "Preparing a download" and "Fixes for a plugin without an
// account" steps and tests (task DBR-208 of add-librivox-debrid): the real
// book detail screen of a free plugin without an account, over the real
// download enqueuer, a scripted `getDownload` and the scenario's fake clock.
// Nothing here uses a real timer: waits run on the scenario clock.

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/features/downloads/preparing_view.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'book_detail_harness.dart';
import 'plugin_ui_harness.dart';
import 'search_a11y_harness.dart';
import 'search_harness.dart' show searchScenario;

DownloadDescriptor preparedDescriptor() => DownloadDescriptor(
  files: [
    DownloadFile(
      url: Uri.https('files.example', '/a.mp3'),
      sizeBytes: 1000,
      mimeType: 'audio/mpeg',
    ),
  ],
);

/// The Downloads tab's controller over the preparing entries of the
/// scenario's download queue ([InMemoryPreparingEntries]): what the real
/// controller does for an entry without files. Cancel removes the entry (the
/// manager's cancel), "Try again" puts a stopped entry back to preparing (the
/// manager's retry); the download step follows the queue.
class QueueDownloadsController implements DownloadsController {
  QueueDownloadsController(this._queue, this._clock);

  final InMemoryPreparingEntries _queue;
  final Clock _clock;

  /// The actions called, as `action:entryId`.
  final calls = <String>[];

  List<DownloadItem> _snapshot() => [
    for (final e in _queue.queue)
      DownloadItem(
        entry: e,
        bytesDone: 0,
        totalBytes: 0,
        sampledAt: _clock.now(),
        sourceName: 'LibriVox',
      ),
  ];

  @override
  Stream<List<DownloadItem>> get items => Stream.multi((out) {
    out.add(_snapshot());
    final sub = _queue.changes.listen((_) => out.add(_snapshot()));
    out.onCancel = sub.cancel;
  });

  @override
  Future<void> cancel(String entryId) async {
    calls.add('cancel:$entryId');
    await _queue.remove(entryId);
  }

  @override
  Future<void> retry(String entryId) async {
    calls.add('retry:$entryId');
    await _queue.restart(entryId, at: _clock.now());
  }

  @override
  Stream<DownloadStorageSummary> get storage =>
      Stream.value(DownloadStorageSummary.unknown);

  @override
  Future<void> recheckStorage() async {}

  @override
  Future<void> pause(String entryId) async {}

  @override
  Future<void> resume(String entryId) async {}

  @override
  Future<void> downloadNowOnCellular(String entryId) async {}

  @override
  Future<void> clearFinished(String entryId) async {}

  @override
  Future<void> openInLibrary(String bookId) async {}

  @override
  Future<int> resumeAfterSignIn(String pluginId) async => 0;

  @override
  Future<int> inProgressCount(String pluginId) async => 0;

  @override
  Future<int> cancelAllForPlugin(String pluginId) async => 0;
}

/// The Search scenario's network as the download step reads it.
final class _ScenarioOnline implements ConnectivityPort {
  const _ScenarioOnline();

  @override
  bool get isOnline => searchScenario.connectivity.isOnline;
}

/// What one scenario scripts and remembers.
class PreparingWorld {
  late final FakeDownloadSink sink = FakeDownloadSink();

  /// The preparing entries of the scenario's download queue, on the scenario
  /// clock.
  late final InMemoryPreparingEntries queue = InMemoryPreparingEntries(
    clock: bookScenario.clock,
  );

  /// The Downloads tab's controller over [queue].
  late final QueueDownloadsController controller = QueueDownloadsController(
    queue,
    bookScenario.clock,
  );

  /// The scripted `getDownload`: rate-limited, 30 seconds, until changed.
  late final FakeDownloadDescriptorPort descriptors =
      FakeDownloadDescriptorPort(
        (_) async => const StartDescriptorFailed(
          'rate-limited',
          retryAfterSeconds: 30,
          pluginHasAccount: false,
        ),
      );

  /// The queue of the notification scenario and the summary built from it.
  List<DownloadItem> notificationItems = const [];
  AndroidQueueSummary? notificationSummary;

  /// `getDownload` calls at the moment the user last tapped.
  int callsAtTap = 0;

  /// Time to pass after the tap (the "keeps failing for 30 minutes" step).
  Duration elapseAfterTap = Duration.zero;

  bool downloadTapped = false;
}

PreparingWorld? _world;

PreparingWorld get preparingWorld {
  if (_world == null) {
    _world = PreparingWorld();
    addTearDown(() => _world = null);
  }
  return _world!;
}

/// Opens the book screen of a free [source] plugin that has no account.
/// Announcements are recorded from the start.
Future<void> openFreeBookScreen(
  WidgetTester tester, {
  String source = 'LibriVox',
}) async {
  final world = preparingWorld;
  recordAnnouncements(tester);
  final pluginId = pluginScenario.plugin(source).id;
  bookScenario
    ..details = draculaDetails(
      id: '$pluginId-0',
      availability: const FreeAvailability(),
      methods: const [AcquireMethod.free],
    )
    ..account = const AcquisitionAccount.none()
    ..downloads = AcquisitionEnqueuer(
      descriptors: world.descriptors,
      manager: world.sink,
      preparing: world.queue,
      // The network the Search scenario owns: the Downloads row and the
      // book screen read it too.
      connectivity: const _ScenarioOnline(),
      onlineChanges: searchScenario.connectivity.changes,
      pluginNameOf: (_) async => source,
      clock: bookScenario.clock,
    )
    ..extraOverrides.addAll([
      downloadsControllerProvider.overrideWithValue(world.controller),
      downloadsClockProvider.overrideWithValue(bookScenario.clock),
    ]);
  await openBookFromSearch(tester, source: source);
}

/// Moves the scenario clock by [by] in steps of [step], letting the screen
/// and the waiting download step run after each one.
Future<void> passTime(
  WidgetTester tester,
  Duration by, {
  Duration step = const Duration(seconds: 1),
}) async {
  var left = by;
  while (left > Duration.zero) {
    final d = left < step ? left : step;
    bookScenario.clock.advance(d);
    await tester.pump();
    left -= d;
  }
}

/// Taps the button called [label] of the book screen.
Future<void> tapBookButton(WidgetTester tester, String label) async {
  final world = preparingWorld;
  world.callsAtTap = world.descriptors.calls;
  final button = find.descendant(
    of: find.byType(PluginBookDetailScreen),
    matching: find.text(label),
  );
  await tester.ensureVisible(button.first);
  await tester.tap(button.first);
  await tester.pump();
  await tester.pump();
  if (label == 'Download') {
    world.downloadTapped = true;
    if (world.elapseAfterTap > Duration.zero) {
      await passTime(
        tester,
        world.elapseAfterTap,
        step: const Duration(seconds: 30),
      );
      await tester.pump();
      await tester.pump();
    }
  }
}

// ---------------------------------------------------- preparing entry (D15)

/// Answers `getDownload` with a still-preparing failure carrying [detail].
void answerPreparing(PreparingDetail? detail) {
  preparingWorld.descriptors.handler = (_) async => StartDescriptorFailed(
    'rate-limited',
    retryAfterSeconds: 30,
    pluginHasAccount: false,
    preparing: detail,
  );
}

/// Shows the Downloads tab from wherever the app is (the router's `go`, as a
/// tap on the bottom bar does), with bounded pumps: the preparing bar
/// animates, so nothing here settles.
Future<void> showDownloadsTab(WidgetTester tester) async {
  if (find.byType(DownloadsScreen).evaluate().isEmpty) {
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .go(AppRoutes.downloads);
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// [matching] inside the Downloads tab.
Finder inDownloads(Finder matching) =>
    find.descendant(of: find.byType(DownloadsScreen), matching: matching);

/// The one preparing row of the Downloads tab (its entry id).
String preparingRowId() {
  final entries = preparingWorld.queue.queue;
  expect(entries, hasLength(1));
  return entries.single.id;
}

/// The progress bar of the preparing entry.
LinearProgressIndicator preparingBar(WidgetTester tester) =>
    tester.widget<LinearProgressIndicator>(
      inDownloads(find.byKey(preparingProgressKey(preparingRowId()))),
    );
