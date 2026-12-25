// Shared by notification_actions_test.dart and the BDD steps of task 3.29
// (finished and needs-attention notifications): the real app with the real
// watcher, the real download notifier over the test's fake local notifier,
// the scripted Downloads controller and clock of downloads_harness.dart, a
// scripted plugin side and account launcher, and the app's own
// resume-after-sign-in rule over the scripted controller.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/download_outcome_notifications.dart';
import 'package:golpo/features/downloads/download_outcome_notifications_providers.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/library/library_storage_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart' show Navigator;

import 'downloads_harness.dart';
import 'library_harness.dart';
import 'notification_harness.dart';
import 'player_ui_harness.dart';
import 'plugin_ui_harness.dart';
import 'shell_harness.dart';

/// An account launcher whose sign-in succeeds and is reported like the
/// host's account service reports one.
final class OutcomeAccounts implements PluginAccountLauncher {
  OutcomeAccounts(this.world);

  final OutcomeWorld world;
  final signIns = <String>[];

  @override
  Future<void> signIn(String pluginId) async {
    signIns.add(pluginId);
    world.accountChanges.add(
      PluginAccountChange(
        pluginId,
        PluginAccountSnapshot(
          state: PluginAccountState.signedIn,
          summary: const PluginAccountSummary(signedIn: true),
          updatedAt: DateTime.utc(2026, 12, 25),
        ),
      ),
    );
  }

  @override
  Future<void> signOut(String pluginId) async {}
}

/// One scenario of the finished and attention notifications.
final class OutcomeWorld {
  OutcomeWorld() {
    accounts = OutcomeAccounts(this);
  }

  DownloadsScenario get downloads => downloadsScenario;

  /// Whether the app is in the background (the watcher posts only then).
  bool background = true;

  final accountChanges = StreamController<PluginAccountChange>.broadcast(
    sync: true,
  );
  late final OutcomeAccounts accounts;

  /// The book the scenario is about, once one finished.
  String? bookId;

  /// The plugin the scenario is about.
  String pluginId = 'librivox';

  int _n = 0;

  /// The notifications on screen now.
  List<LocalNotification> get active => testNotifier.active.values.toList();

  /// The notifications on screen now on [type]'s channel.
  List<LocalNotification> activeOf(DownloadNotificationType type) => [
    for (final n in active)
      if (n.channel.id == downloadChannelOf(type).id) n,
  ];

  /// The one notification on screen whose button reads [label].
  LocalNotification withAction(String label) {
    final matches = [
      for (final n in active)
        if (n.actions.any((a) => a.label == label)) n,
    ];
    expect(matches, hasLength(1), reason: 'one notification with "$label"');
    return matches.single;
  }

  /// A queue entry.
  DownloadItem item(
    String title, {
    String? id,
    String? bookId,
    String? pluginId,
    DownloadEntryState state = DownloadEntryState.active,
    DownloadKind kind = DownloadKind.audiobook,
    String? reason,
    String? fix,
    String? source = 'LibriVox',
    String? message,
    String? errorCode,
    String? itemId,
    String? metadataJson,
  }) {
    final n = _n++;
    return DownloadItem(
      entry: DownloadEntry(
        id: id ?? 'entry$n',
        kind: kind,
        bookId: bookId ?? 'book$n',
        pluginId: pluginId ?? this.pluginId,
        itemId: itemId ?? 'item$n',
        title: title,
        state: state,
        stateReason: reason,
        attentionFix: fix,
        metadataJson: metadataJson,
        queueOrder: n,
        cellularOnce: false,
        enqueuedAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        finishedAt: state == DownloadEntryState.finished
            ? DateTime.utc(2026)
            : null,
      ),
      bytesDone: 0,
      totalBytes: 1000,
      sampledAt: downloads.clock.now(),
      sourceName: source,
      pluginMessage: message,
      errorCode: errorCode,
    );
  }

  /// [base] (same entry) in [state], with [reason] and [fix].
  DownloadItem moved(
    DownloadItem base,
    DownloadEntryState state, {
    String? reason,
    String? fix,
  }) {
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
        stateReason: reason,
        attentionFix: fix,
        queueOrder: e.queueOrder,
        cellularOnce: false,
        enqueuedAt: e.enqueuedAt,
        updatedAt: e.updatedAt,
        finishedAt: state == DownloadEntryState.finished
            ? downloads.clock.now()
            : null,
      ),
      bytesDone: base.bytesDone,
      totalBytes: base.totalBytes,
      sampledAt: downloads.clock.now(),
      sourceName: base.sourceName,
      pluginMessage: base.pluginMessage,
      errorCode: base.errorCode,
    );
  }

  /// Closes the account changes.
  Future<void> dispose() => accountChanges.close();

  /// The app's watcher (once [startOutcomeApp] ran).
  DownloadOutcomeNotifications? watcher;
}

OutcomeWorld? _world;

/// Whether the running test is one of these scenarios.
bool get outcomeWorldActive => _world != null;

/// The scenario of the running test, created on first use.
OutcomeWorld get outcomeWorld {
  if (_world == null) {
    final world = _world = OutcomeWorld();
    addTearDown(() async {
      _world = null;
      await world.dispose();
    });
  }
  return _world!;
}

/// Starts the real app on [location] over the world, with the watcher
/// running as `DownloadsStarter` runs it, and the app's resume-after-sign-in
/// rule over the scripted controller.
Future<void> startOutcomeApp(
  WidgetTester tester, {
  String location = AppRoutes.library,
}) async {
  if (golpoAppPumped) return;
  final world = outcomeWorld;
  final s = world.downloads;
  await pumpGolpoApp(
    tester,
    location: location,
    overrides: [
      ...pluginScenario.overrides(),
      downloadsControllerProvider.overrideWithValue(s.controller),
      downloadsClockProvider.overrideWithValue(s.clock),
      downloadOutcomeNotificationsEnabledProvider.overrideWithValue(true),
      downloadNotificationsInForegroundProvider.overrideWithValue(
        () => !world.background,
      ),
      pluginAccountLauncherProvider.overrideWithValue(world.accounts),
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
  final container = appContainer(tester);
  final hold = container.listen(
    downloadOutcomeNotificationsProvider,
    (_, _) {},
  );
  addTearDown(hold.close);
  world.watcher = await container.read(
    downloadOutcomeNotificationsProvider.future,
  );
  final resumes = resumeDownloadsOnSignIn(
    world.accountChanges.stream,
    s.controller.resumeAfterSignIn,
  );
  addTearDown(resumes.cancel);
  await settleOutcome(tester);
}

/// Lets the watcher handle everything it was sent.
Future<void> settleOutcome(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    await outcomeWorld.watcher?.settled;
  }
}

/// Sets the queue and lets the watcher react.
Future<void> setOutcomeQueue(
  WidgetTester tester,
  List<DownloadItem> items,
) async {
  outcomeWorld.downloads.controller.set(items);
  await settleOutcome(tester);
}

/// Taps the button [label] of the one notification that has it, the way
/// the platform delivers it (the button id, and the payload).
Future<void> tapOutcomeAction(WidgetTester tester, String label) async {
  final n = outcomeWorld.withAction(label);
  final action = n.actions.firstWhere((a) => a.label == label);
  testNotifier.tap(actionId: action.id, payload: n.payload);
  await settleOutcome(tester);
  await tester.pumpAndSettle();
  await settleOutcome(tester);
}

/// Taps the body of [n].
Future<void> tapOutcomeBody(WidgetTester tester, LocalNotification n) async {
  testNotifier.tap(payload: n.payload);
  await settleOutcome(tester);
  await tester.pumpAndSettle();
}

/// The library books [titles] finish downloading one after the other,
/// [gap] apart, while the app is in the background. Returns their items as
/// finished.
Future<List<DownloadItem>> finishBooksInBackground(
  WidgetTester tester,
  List<String> titles, {
  Duration gap = Duration.zero,
}) async {
  final world = outcomeWorld..background = true;
  final books = [for (final t in titles) await testLibrary.addBook(t)];
  await startOutcomeApp(tester);
  var queue = [
    for (final b in books) world.item(b.title, bookId: b.id, id: 'e-${b.id}'),
  ];
  await setOutcomeQueue(tester, queue);
  for (var i = 0; i < queue.length; i++) {
    if (i > 0) world.downloads.clock.advance(gap);
    queue = [
      for (final (j, q) in queue.indexed)
        j == i ? world.moved(q, DownloadEntryState.finished) : q,
    ];
    await setOutcomeQueue(tester, queue);
  }
  world.bookId = books.first.id;
  return queue;
}

/// [count] entries of [world]'s plugin stop one after the other while the
/// app is in the background, each with [reason] and [fix].
Future<List<DownloadItem>> failInBackground(
  WidgetTester tester,
  List<String> titles, {
  required String reason,
  String? fix,
  String location = AppRoutes.settings,
}) async {
  final world = outcomeWorld..background = true;
  await startOutcomeApp(tester, location: location);
  var queue = [for (final t in titles) world.item(t)];
  await setOutcomeQueue(tester, queue);
  for (var i = 0; i < queue.length; i++) {
    queue = [
      for (final (j, q) in queue.indexed)
        j == i
            ? world.moved(
                q,
                DownloadEntryState.needsAttention,
                reason: reason,
                fix: fix,
              )
            : q,
    ];
    await setOutcomeQueue(tester, queue);
    world.downloads.clock.advance(const Duration(seconds: 20));
  }
  return queue;
}

/// The finished notification of the scenario's book, if it is on screen.
LocalNotification? get shownFinishedNotification {
  final id = outcomeWorld.bookId;
  return id == null ? null : testNotifier.active[finishedNotificationId(id)];
}

/// Where the app's router is.
String outcomeLocation(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Navigator).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();
