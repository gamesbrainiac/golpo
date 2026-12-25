// Shared by the Android progress notification test and its BDD steps (task
// 3.27 of add-search-and-downloads): the real bridge over the scripted
// Downloads controller and clock of downloads_harness.dart, a fake of the
// native notification that records every summary it is sent, and the real
// cancel confirmation in a small app.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'downloads_harness.dart';

/// The native notification as the bridge sees it.
class FakeQueueNotificationPlatform implements QueueNotificationPlatform {
  /// Every summary sent, oldest first.
  final published = <AndroidQueueSummary>[];

  /// How many times the notification was removed.
  int clears = 0;

  /// How many times the app said it is in the foreground.
  int foregroundedCalls = 0;

  /// What `takeQueueActions` answers (then empty).
  final pending = <QueueNotificationAction>[];

  final _actions = StreamController<QueueNotificationAction>.broadcast(
    sync: true,
  );
  final _limits = StreamController<String>.broadcast(sync: true);

  /// Whether a notification is on screen now.
  bool get showing => published.isNotEmpty && !_clearedLast;
  bool _clearedLast = false;

  /// The summary on screen now.
  AndroidQueueSummary get shown {
    if (!showing) throw StateError('No progress notification is shown');
    return published.last;
  }

  /// The user taps a button of the notification.
  void tap(QueueNotificationAction action) => _actions.add(action);

  /// Android stopped the transfer [id] at the foreground time limit.
  void timeLimit(String id) => _limits.add(id);

  @override
  Future<void> publish(AndroidQueueSummary summary) async {
    published.add(summary);
    _clearedLast = false;
  }

  @override
  Future<void> clear() async {
    clears++;
    _clearedLast = true;
  }

  @override
  Future<void> foregrounded() async => foregroundedCalls++;

  @override
  Future<List<QueueNotificationAction>> takePendingActions() async {
    final out = List.of(pending);
    pending.clear();
    return out;
  }

  @override
  Stream<QueueNotificationAction> get actions => _actions.stream;

  @override
  Stream<String> get timeLimits => _limits.stream;
}

/// One progress notification scenario.
class ProgressNotificationWorld {
  ProgressNotificationWorld();

  final DownloadsScenario s = downloadsScenario;
  final platform = FakeQueueNotificationPlatform();
  final navigatorKey = GlobalKey<NavigatorState>();

  /// The "Download progress" switch.
  bool progressOn = true;

  /// The title the scenario is about, and the rest of its queue.
  DownloadItem? focus;
  List<DownloadItem> rest = const [];

  /// The titles the cancel confirmation was opened for.
  final confirmations = <String>[];

  AndroidProgressNotificationBridge? _bridge;

  AndroidProgressNotificationBridge get bridge =>
      _bridge ?? (throw StateError('The bridge was not started'));

  FakeDownloadsController get controller => s.controller;

  /// Pumps a small app (for the confirmation dialog) and starts the bridge.
  Future<void> start(WidgetTester tester) async {
    if (_bridge != null) return;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    );
    final bridge = _bridge = AndroidProgressNotificationBridge(
      controller: s.controller,
      platform: platform,
      clock: s.clock,
      progressOn: () async => progressOn,
      confirmCancel: (title) {
        confirmations.add(title);
        return confirmCancelDownload(navigatorKey.currentContext!, title);
      },
    );
    addTearDown(bridge.dispose);
    bridge.start();
    await settle(tester);
  }

  /// Sets the queue and lets the throttled summary through.
  Future<void> setQueue(WidgetTester tester, List<DownloadItem> items) async {
    s.controller.set(items);
    await settle(tester);
  }

  /// Lets everything pending run: microtasks, the throttle's timer, the
  /// platform calls.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    s.clock.advance(DownloadsPolicy.progressInterval);
    await tester.pump();
    await _bridge?.settled;
    await tester.pump();
  }

  /// [title] at [doneMb] of [totalMb] megabytes with [minutesLeft] left at
  /// a steady rate (measured over 10 seconds), and [queued] titles behind it.
  Future<DownloadItem> titleAt(
    WidgetTester tester, {
    String title = 'Dracula',
    int doneMb = 210,
    int totalMb = 500,
    int minutesLeft = 12,
    int queued = 2,
  }) async {
    final total = totalMb * 1000000;
    final done = doneMb * 1000000;
    final rate = (total - done) ~/ (minutesLeft * 60) + 1;
    await start(tester);
    final base = s.item(title, totalMb: totalMb, bytesDone: done - 10 * rate);
    final waiting = [
      for (var i = 0; i < queued; i++)
        s.item('Queued $i', state: DownloadEntryState.queued),
    ];
    await setQueue(tester, [base, ...waiting]);
    // setQueue moved the clock on by one throttle interval already.
    s.clock.advance(
      const Duration(seconds: 10) - DownloadsPolicy.progressInterval,
    );
    final now = s.moved(base, done);
    focus = now;
    rest = waiting;
    await setQueue(tester, [now, ...waiting]);
    return now;
  }
}

ProgressNotificationWorld? _world;

/// The scenario's world; reset after the test.
ProgressNotificationWorld get progressNotificationWorld {
  if (_world == null) {
    _world = ProgressNotificationWorld();
    addTearDown(() => _world = null);
  }
  return _world!;
}

/// Whether a scenario of this test set up a progress notification.
bool get progressNotificationWorldActive => _world != null;
