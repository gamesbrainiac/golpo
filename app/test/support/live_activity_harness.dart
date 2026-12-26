// Shared by the Live Activity test and its BDD steps (task 3.32 of
// add-search-and-downloads): the real bridge over the scripted Downloads
// controller and clock of downloads_harness.dart and a fake of the native
// channel that records every call.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';

import 'downloads_harness.dart';

/// The native side as the bridge sees it.
class FakeLiveActivityPlatform implements LiveActivityPlatform {
  /// Every call, oldest first: `availability`, `start`, `update`, `end`.
  final calls = <String>[];

  /// The states sent with `start` and `update`, and the one of each `end`.
  final started = <LiveActivityState>[];
  final updates = <LiveActivityState>[];
  final ends = <LiveActivityState?>[];

  /// What `availability` answers.
  LiveActivityAvailability available = LiveActivityAvailability.available;

  /// Whether `start` shows an activity.
  bool startWorks = true;

  /// What the next `update` answers (then back to updated).
  LiveActivityUpdate nextUpdate = LiveActivityUpdate.updated;

  /// When set, every call throws it.
  Object? failWith;

  /// Whether an activity is on the lock screen now.
  bool showing = false;

  int count(String call) => calls.where((c) => c == call).length;

  void _enter(String call) {
    calls.add(call);
    final e = failWith;
    if (e != null) throw e;
  }

  @override
  Future<LiveActivityAvailability> availability() async {
    _enter('availability');
    return available;
  }

  @override
  Future<bool> start(LiveActivityState state) async {
    _enter('start');
    started.add(state);
    showing = startWorks;
    return startWorks;
  }

  @override
  Future<LiveActivityUpdate> update(LiveActivityState state) async {
    _enter('update');
    updates.add(state);
    final answer = nextUpdate;
    nextUpdate = LiveActivityUpdate.updated;
    if (answer != LiveActivityUpdate.updated) showing = false;
    return answer;
  }

  @override
  Future<void> end([LiveActivityState? last]) async {
    _enter('end');
    ends.add(last);
    showing = false;
  }

  /// Buttons pressed while Dart did not listen yet.
  final pendingCommands = <LiveActivityCommand>[];
  final _commands = StreamController<LiveActivityCommand>.broadcast();

  /// A press while the app listens.
  void press(LiveActivityCommand command) => _commands.add(command);

  @override
  Stream<LiveActivityCommand> get commands => _commands.stream;

  @override
  Future<List<LiveActivityCommand>> takePendingCommands() async {
    final taken = List.of(pendingCommands);
    pendingCommands.clear();
    return taken;
  }
}

/// One Live Activity scenario.
class LiveActivityWorld {
  LiveActivityWorld({this.foreground = true, this.onUnsupported});

  /// Told when the platform says the activity can never be shown.
  final void Function()? onUnsupported;

  final DownloadsScenario s = downloadsScenario;
  final platform = FakeLiveActivityPlatform();
  final bool foreground;

  /// The "Download progress" switch.
  bool progressOn = true;

  LiveActivityBridge? _bridge;

  /// What the buttons call (a test sets them before [start]).
  final cancelAsked = <String>[];
  bool cancelConfirmed = false;
  final played = <String>[];
  var downloadsOpened = 0;

  LiveActivityBridge get bridge =>
      _bridge ?? (throw StateError('The bridge was not started'));

  /// Starts the bridge (once).
  void start() {
    if (_bridge != null) return;
    final b = _bridge = LiveActivityBridge(
      controller: s.controller,
      platform: platform,
      clock: s.clock,
      progressOn: () async => progressOn,
      confirmCancel: (title) async {
        cancelAsked.add(title);
        return cancelConfirmed;
      },
      play: (bookId) async => played.add(bookId),
      openDownloads: () async => downloadsOpened++,
      onUnsupported: onUnsupported,
      foreground: foreground,
    );
    addTearDown(b.dispose);
    b.start();
  }

  /// Sets the queue and lets the bridge act on it.
  Future<void> setQueue(
    List<DownloadItem> items, [
    WidgetTester? tester,
  ]) async {
    s.controller.set(items);
    start();
    await settle(tester);
  }

  /// The title the scenario is about.
  DownloadItem? focus;

  /// Lets everything pending run. Widget steps give their [tester], whose
  /// pump runs the microtasks; plain tests wait one turn of the event loop
  /// (the queue's events arrive then).
  Future<void> settle([WidgetTester? tester]) async {
    if (tester != null) {
      await tester.pump();
    } else {
      await Future<void>.delayed(Duration.zero);
    }
    await bridge.settled;
  }
}

LiveActivityWorld? _world;

/// The scenario's world; reset after the test.
LiveActivityWorld get liveActivityWorld {
  if (_world == null) {
    _world = LiveActivityWorld();
    addTearDown(() => _world = null);
  }
  return _world!;
}

/// Whether a scenario of this test set up a Live Activity.
bool get liveActivityWorldActive => _world != null;
