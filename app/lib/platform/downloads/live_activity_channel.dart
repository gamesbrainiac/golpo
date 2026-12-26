/// The Dart side of the iOS download Live Activity (task 3.32 of
/// add-search-and-downloads; design D13 and D16, spec "iOS download Live
/// Activity").
///
/// Channel `golpo/live_activity`, answered by `LiveActivityChannel.swift`:
/// - `availability()` -> `available`, `disabled` (the user turned Live
///   Activities off for Golpo, or this device has none), `unsupported` (iOS
///   before 16.1, or the extension was removed from the app).
/// - `start(state)` -> true when an activity is shown (an activity left by
///   an earlier run of the app is taken over, never doubled).
/// - `update(state)` -> `updated`, `gone` (none runs: the system ended it at
///   its time limit or its update budget) or `dismissed` (the user swiped it
///   away).
/// - `end({state})`: ends it; with `state` (phase `finished`) the lock screen
///   shows that last title for a few seconds first. Answers null.
///
/// - `takeCommands()` -> the buttons pressed while no Dart listened (a list of
///   `{command, entryId}`, oldest first), and from then on the native side
///   calls `command` on this channel with the same map for every press
///   (task 3.31, iOS 17 and later): `pause`, `resume`, `confirmCancel`,
///   `play` (each for the entry the button was drawn for) and
///   `openDownloads` (a tap on the activity). [LiveActivityBridge.handle]
///   checks each against the queue and runs it through the same
///   [DownloadsController] as the Downloads tab and the Android
///   notification's buttons; Cancel only asks "Cancel <title>?" in the app.
///
/// `state` is a map of `title`, `phase` (`downloading`, `paused` or
/// `finished`), `bytesDone`, `totalBytes`, `secondsLeft` (or null), `queued`
/// and `entryId` (what the buttons act on, never drawn): a title, counts and
/// sizes, nothing else. No address, provider key, token or path crosses the
/// channel, and the native side filters the title again.
///
/// [LiveActivityBridge] follows the queue and decides everything: no
/// activity unless there is one to show, one for the whole queue, 1% steps
/// while the app runs and file boundaries only while it is suspended, a new
/// request when the app returns, no new one after a swipe, an end whenever
/// the queue goes quiet. It is a [DownloadProgressSurface], like the Android
/// notification, so the queue does not know which one it feeds. A failing
/// channel call is logged by its type only and never reaches a download.
///
/// While a debrid provider is still preparing the files an entry has no
/// bytes to show: the spec is silent, so it is not counted and not named
/// (as on Android), and an activity starts only once bytes flow.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo/features/downloads/download_rate_tracker.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/outside_app_text.dart';
import 'package:golpo/platform/downloads/download_progress_surface.dart';
import 'package:golpo_core/golpo_core.dart';

/// The channel the Runner registers.
const liveActivityChannelName = 'golpo/live_activity';

/// Whether a Live Activity can be shown now.
enum LiveActivityAvailability {
  available,
  disabled,
  unsupported;

  /// The one named [wire]; anything else is [unsupported].
  static LiveActivityAvailability parse(Object? wire) {
    for (final a in values) {
      if (a.name == wire) return a;
    }
    return unsupported;
  }
}

/// An entry id the activity's buttons may carry (the rule of the Android
/// notification's buttons, `DownloadLimits.maxEntryIdLength`).
bool isLiveActivityEntryId(String id) => _entryId.hasMatch(id);

final _entryId = RegExp(
  '^[A-Za-z0-9_-]{1,${DownloadLimits.maxEntryIdLength}}\$',
);

/// What a button of the activity (or a tap on it) asks for.
enum LiveActivityCommandKind {
  pause,
  resume,

  /// Opens the app's "Cancel <title>?" question; cancels nothing by itself.
  confirmCancel,
  play,

  /// A tap on the activity: the Downloads tab.
  openDownloads;

  /// Whether the command names an entry.
  bool get needsEntry => this != openDownloads;
}

/// One press, read from the channel.
@immutable
final class LiveActivityCommand {
  const LiveActivityCommand(this.kind, [this.entryId]);

  final LiveActivityCommandKind kind;

  /// A well-formed id of the entry the button was drawn for; null only for
  /// [LiveActivityCommandKind.openDownloads].
  final String? entryId;

  /// Reads a channel map; null when it is not one, the command is unknown,
  /// or an entry is missing or malformed.
  static LiveActivityCommand? fromChannel(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['command'];
    LiveActivityCommandKind? kind;
    for (final k in LiveActivityCommandKind.values) {
      if (k.name == name) kind = k;
    }
    if (kind == null) return null;
    if (!kind.needsEntry) return LiveActivityCommand(kind);
    final id = raw['entryId'];
    if (id is! String || !isLiveActivityEntryId(id)) return null;
    return LiveActivityCommand(kind, id);
  }

  @override
  bool operator ==(Object other) =>
      other is LiveActivityCommand &&
      other.kind == kind &&
      other.entryId == entryId;

  @override
  int get hashCode => Object.hash(kind, entryId);

  @override
  String toString() => 'LiveActivityCommand(${kind.name})';
}

/// What the activity shows.
enum LiveActivityPhase { downloading, paused, finished }

/// What `update` answered.
enum LiveActivityUpdate {
  updated,
  gone,
  dismissed;

  /// The one named [wire]; anything else is [updated] (an unreadable answer
  /// changes nothing).
  static LiveActivityUpdate parse(Object? wire) {
    for (final a in values) {
      if (a.name == wire) return a;
    }
    return updated;
  }
}

/// One state of the activity, as sent.
@immutable
final class LiveActivityState {
  const LiveActivityState({
    required this.title,
    required this.phase,
    this.bytesDone = 0,
    this.totalBytes = 0,
    this.secondsLeft,
    this.queued = 0,
    this.entryId,
  });

  final String title;
  final LiveActivityPhase phase;
  final int bytesDone;

  /// 0 when the size is not known: no bar and no percent then.
  final int totalBytes;
  final int? secondsLeft;

  /// Titles waiting behind this one.
  final int queued;

  /// The queue entry of [title]: the buttons of the activity act on exactly
  /// this one. Never drawn.
  final String? entryId;

  /// Percent done, rounded down, or null when the size is not known.
  int? get percent {
    if (totalBytes <= 0) return null;
    final p = bytesDone * 100 ~/ totalBytes;
    return p < 0 ? 0 : (p > 100 ? 100 : p);
  }

  /// The channel map `DownloadActivityState(channel:)` reads.
  Map<String, Object?> toChannel() => {
    'title': OutsideAppText.title(title),
    'phase': phase.name,
    'bytesDone': bytesDone,
    'totalBytes': totalBytes,
    'secondsLeft': secondsLeft,
    'queued': queued,
    'entryId': entryId != null && isLiveActivityEntryId(entryId!)
        ? entryId
        : null,
  };

  @override
  String toString() => 'LiveActivityState($title, ${phase.name}, $percent%)';
}

/// What the bridge needs of the platform. [ChannelLiveActivityPlatform] in
/// the app; a fake in tests.
abstract interface class LiveActivityPlatform {
  Future<LiveActivityAvailability> availability();

  /// True when an activity is shown afterwards.
  Future<bool> start(LiveActivityState state);

  Future<LiveActivityUpdate> update(LiveActivityState state);

  /// Ends the activity, after showing [last] for a few seconds when given.
  Future<void> end([LiveActivityState? last]);

  /// The buttons pressed while the app listens.
  Stream<LiveActivityCommand> get commands;

  /// The buttons pressed while no Dart listened, oldest first, once; the
  /// native side forwards every later press to [commands].
  Future<List<LiveActivityCommand>> takePendingCommands();
}

/// [LiveActivityPlatform] over the `golpo/live_activity` channel. Every
/// failure is logged without content and answered as "nothing happened".
final class ChannelLiveActivityPlatform implements LiveActivityPlatform {
  ChannelLiveActivityPlatform({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(liveActivityChannelName) {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'command') return null;
      final command = LiveActivityCommand.fromChannel(call.arguments);
      if (command != null) _commands.add(command);
      return null;
    });
  }

  final MethodChannel _channel;
  final _commands = StreamController<LiveActivityCommand>.broadcast();

  @override
  Stream<LiveActivityCommand> get commands => _commands.stream;

  @override
  Future<List<LiveActivityCommand>> takePendingCommands() async {
    final raw = await _call('takeCommands');
    return [
      if (raw is List)
        for (final item in raw) ?LiveActivityCommand.fromChannel(item),
    ];
  }

  Future<Object?> _call(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on Object catch (e) {
      debugPrint('Golpo: live activity: $method: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<LiveActivityAvailability> availability() async {
    try {
      return LiveActivityAvailability.parse(
        await _channel.invokeMethod<Object?>('availability'),
      );
    } on PlatformException catch (e) {
      // The question failed, which says nothing about the extension: "not
      // now", so the bridge asks again. `unsupported` would be final.
      debugPrint('Golpo: live activity: availability: ${e.runtimeType}');
      return LiveActivityAvailability.disabled;
    } on Object catch (e) {
      debugPrint('Golpo: live activity: availability: ${e.runtimeType}');
      return LiveActivityAvailability.unsupported;
    }
  }

  @override
  Future<bool> start(LiveActivityState state) async =>
      await _call('start', state.toChannel()) == true;

  @override
  Future<LiveActivityUpdate> update(LiveActivityState state) async =>
      LiveActivityUpdate.parse(await _call('update', state.toChannel()));

  @override
  Future<void> end([LiveActivityState? last]) async {
    await _call('end', last == null ? null : {'state': last.toChannel()});
  }
}

/// The state of the activity for [items], or null when there is nothing to
/// show: no audiobook that transfers, waits or is paused. Text entries are
/// quiet and pending acquisitions and preparing entries are not downloads
/// yet, so none of them counts or is named. [timeLeft] gives an active
/// entry's estimate ([DownloadRateTracker.remaining]).
LiveActivityState? buildLiveActivityState(
  List<DownloadItem> items, {
  Duration? Function(DownloadItem item)? timeLeft,
}) => _currentOf(items, timeLeft)?.state;

({LiveActivityState state, DownloadItem item})? _currentOf(
  List<DownloadItem> items,
  Duration? Function(DownloadItem item)? timeLeft,
) {
  final audiobooks = [
    for (final i in items)
      if (!i.isText && i.pending == null) i,
  ];
  bool inState(DownloadItem i, Set<DownloadEntryState> states) =>
      states.contains(i.entry.state);
  final active = [
    for (final i in audiobooks)
      if (i.entry.state == DownloadEntryState.active) i,
  ];
  final waiting = [
    for (final i in audiobooks)
      if (inState(i, {
        DownloadEntryState.queued,
        DownloadEntryState.waiting,
        DownloadEntryState.paused,
      }))
        i,
  ];
  final DownloadItem current;
  if (active.isNotEmpty) {
    current = active.first;
  } else if (waiting.isNotEmpty) {
    current = waiting.first;
  } else {
    return null;
  }
  final isActive = active.isNotEmpty;
  final queued = isActive ? waiting.length : waiting.length - 1;
  return (
    item: current,
    state: LiveActivityState(
      title: current.entry.title,
      phase: isActive
          ? LiveActivityPhase.downloading
          : LiveActivityPhase.paused,
      bytesDone: current.bytesDone,
      totalBytes: current.sizeUnknown ? 0 : current.totalBytes,
      secondsLeft: isActive ? timeLeft?.call(current)?.inSeconds : null,
      queued: queued,
      entryId: current.id,
    ),
  );
}

/// Keeps the Live Activity in step with the queue. See the library comment.
/// [start] once; [dispose] when the app scope goes.
final class LiveActivityBridge implements DownloadProgressSurface {
  /// [progressOn] reads the "Download progress" switch.
  LiveActivityBridge({
    required this.controller,
    required this.platform,
    required this.clock,
    required this.progressOn,
    this.confirmCancel,
    this.play,
    this.openDownloads,
    this.onUnsupported,
    this._foreground = true,
  });

  final DownloadsController controller;
  final LiveActivityPlatform platform;
  final Clock clock;
  final Future<bool> Function() progressOn;

  /// Shows the Downloads tab and asks "Cancel <title>?" (true: confirmed).
  /// Without it Cancel does nothing.
  final Future<bool> Function(String title)? confirmCancel;

  /// Plays the library book [bookId] and shows the player.
  final Future<void> Function(String bookId)? play;

  /// Shows the Downloads tab.
  final Future<void> Function()? openDownloads;

  /// Called once, when the platform answers [LiveActivityAvailability.unsupported]
  /// (iOS without the extension): the app then shows progress in the app only
  /// and hides what would promise more.
  final void Function()? onUnsupported;

  final _tracker = DownloadRateTracker();
  StreamSubscription<List<DownloadItem>>? _subscription;
  StreamSubscription<LiveActivityCommand>? _commandSubscription;
  final _firstItems = Completer<void>();
  List<DownloadItem>? _items;
  bool _disposed = false;
  bool _foreground;
  Future<void> _queue = Future<void>.value();

  // What the bridge believes of the activity.
  bool _active = false;
  DateTime? _startedAt;
  ({String boundary, String step})? _shown;
  LiveActivityAvailability? _availability;

  /// The platform said `unsupported` (the extension is not in the installed
  /// app, or the system has no Live Activities). That cannot change while
  /// the app runs: the bridge never asks the platform anything again.
  bool _unsupported = false;

  // One run is a stretch in which the queue never went quiet.
  bool _dismissed = false;
  final _runIds = <String>{};
  bool _launchChecked = false;

  @override
  void start() {
    _commandSubscription = platform.commands.listen(
      (c) => unawaited(handle(c)),
      onError: (Object e) {
        debugPrint('Golpo: live activity: commands: ${e.runtimeType}');
      },
    );
    unawaited(_runPending());
    _subscription = controller.items.listen(
      (items) {
        _items = items;
        if (!_firstItems.isCompleted) _firstItems.complete();
        for (final i in items) {
          _tracker.observe(i);
        }
        _tracker.retainOnly({for (final i in items) i.id});
        _refresh();
      },
      onError: (Object e) {
        debugPrint('Golpo: live activity: queue: ${e.runtimeType}');
      },
    );
  }

  Future<void> _runPending() async {
    final List<LiveActivityCommand> pending;
    try {
      pending = await platform.takePendingCommands();
    } on Object catch (e) {
      debugPrint('Golpo: live activity: commands: ${e.runtimeType}');
      return;
    }
    if (pending.isEmpty) return;
    await _firstItems.future;
    for (final command in pending) {
      await handle(command);
    }
  }

  /// Runs one press. It acts on the entry the button was drawn for and on no
  /// other, and only when that entry is in a state the button belongs to
  /// (a Pause for an entry that has since finished does nothing). Pause and
  /// Resume go through the same [DownloadsController] as the Downloads tab and
  /// the Android notification's buttons; Cancel asks first and cancels only
  /// when the user confirms in the app. A failure is logged by its type only.
  Future<void> handle(LiveActivityCommand command) async {
    if (_disposed) return;
    try {
      if (command.kind == LiveActivityCommandKind.openDownloads) {
        await openDownloads?.call();
        return;
      }
      final id = command.entryId;
      if (id == null || !isLiveActivityEntryId(id)) return;
      await _firstItems.future;
      final item = _items?.where((i) => i.id == id).firstOrNull;
      if (item == null || item.isText || item.pending != null) return;
      final state = item.entry.state;
      switch (command.kind) {
        case LiveActivityCommandKind.pause:
          if (state == DownloadEntryState.active ||
              state == DownloadEntryState.queued ||
              state == DownloadEntryState.waiting) {
            await controller.pause(id);
          }
        case LiveActivityCommandKind.resume:
          if (state == DownloadEntryState.paused) await controller.resume(id);
        case LiveActivityCommandKind.confirmCancel:
          if (state == DownloadEntryState.finished) return;
          final ask = confirmCancel;
          if (ask != null && await ask(item.entry.title)) {
            await controller.cancel(id);
          }
        case LiveActivityCommandKind.play:
          if (state == DownloadEntryState.finished &&
              item.entry.bookId.isNotEmpty) {
            await play?.call(item.entry.bookId);
          }
        case LiveActivityCommandKind.openDownloads:
          break;
      }
    } on Object catch (e) {
      debugPrint('Golpo: live activity: command: ${e.runtimeType}');
    }
  }

  /// The switch or the system setting may have changed: look again.
  void recheck() {
    if (_unsupported) return;
    _availability = null;
    _refresh();
  }

  /// The app is in the foreground again: the system may have ended the
  /// activity meanwhile, so it is asked for again (unless the user swiped it
  /// away in this run).
  @override
  Future<void> foregrounded() async {
    _foreground = true;
    if (_unsupported) return;
    _availability = null;
    _shown = null;
    _refresh();
    await _queue;
  }

  @override
  void backgrounded() => _foreground = false;

  void _refresh() {
    if (_disposed) return;
    _queue = _queue.then((_) => _apply()).catchError((Object e) {
      debugPrint('Golpo: live activity: ${e.runtimeType}');
    });
  }

  /// Asks the platform once, at launch, so the app knows early whether the
  /// activity can ever be shown ([onUnsupported]). Nothing is started.
  Future<void> probe() {
    _queue = _queue
        .then((_) async {
          await _look();
        })
        .catchError((Object e) {
          debugPrint('Golpo: live activity: ${e.runtimeType}');
        });
    return _queue;
  }

  /// The platform's answer, asked for once until something may have changed.
  /// `unsupported` is final for this run.
  Future<LiveActivityAvailability> _look() async {
    if (_unsupported) return LiveActivityAvailability.unsupported;
    final answer = _availability ??= await platform.availability();
    if (answer == LiveActivityAvailability.unsupported && !_unsupported) {
      _unsupported = true;
      debugPrint('Golpo: live activity: not in this app; progress stays in it');
      onUnsupported?.call();
    }
    return answer;
  }

  Future<void> _apply() async {
    final items = _items;
    if (items == null || _disposed || _unsupported) return;
    bool on;
    try {
      on = await progressOn();
    } on Object {
      on = true;
    }
    final current = _currentOf(items, _tracker.remaining);
    final target = current?.state;
    final firstLook = !_launchChecked;
    _launchChecked = true;

    if (!on || target == null) {
      await _quiet(items, on: on, leftover: firstLook);
      return;
    }
    if (firstLook && target.phase != LiveActivityPhase.downloading) {
      // Nothing downloads: an activity of a killed run is stale.
      await platform.end();
    }
    _trackRun(items);
    if (_dismissed) return;

    final availability = await _look();
    if (availability != LiveActivityAvailability.available) return;

    final now = clock.now();
    if (_active) {
      final age = now.difference(_startedAt!);
      const lifetime = DownloadsPolicy.liveActivityLifetime;
      final renewAt = lifetime - DownloadsPolicy.liveActivityRenewMargin;
      // End cleanly before the system does; a foreground app renews it.
      if (_foreground ? age >= renewAt : age >= lifetime) {
        await platform.end();
        _active = false;
        _shown = null;
      }
    }

    if (!_active) {
      // The system only starts an activity for an app in the foreground, and
      // none is started for a download that is not moving.
      if (!_foreground || target.phase != LiveActivityPhase.downloading) {
        return;
      }
      if (await platform.start(target)) {
        _active = true;
        _startedAt = now;
        _shown = _keyOf(target, current!.item);
      }
      return;
    }

    final key = _keyOf(target, current!.item);
    final shown = _shown;
    if (shown != null &&
        key.boundary == shown.boundary &&
        (!_foreground || key.step == shown.step)) {
      return;
    }
    switch (await platform.update(target)) {
      case LiveActivityUpdate.updated:
        _shown = key;
      case LiveActivityUpdate.dismissed:
        // Not asked for again in this run.
        _active = false;
        _dismissed = true;
        _shown = null;
      case LiveActivityUpdate.gone:
        _active = false;
        _shown = null;
        if (_foreground) {
          if (await platform.start(target)) {
            _active = true;
            _startedAt = now;
            _shown = key;
          }
        }
      // In the background it is asked for again when the app returns.
    }
  }

  /// What makes the activity change: one step of 1% (or of
  /// [DownloadsPolicy.liveActivityUnknownSizeStep] bytes when the size is not
  /// known) in the foreground; only another title, phase, queued count or
  /// finished file in the background.
  ({String boundary, String step}) _keyOf(
    LiveActivityState state,
    DownloadItem item,
  ) => (
    boundary:
        '${item.id}|${state.phase.name}|${state.queued}|${item.filesDone}',
    step:
        '${state.percent ?? 'b${state.bytesDone ~/ DownloadsPolicy.liveActivityUnknownSizeStep}'}',
  );

  /// The titles that transferred in this run, to tell at its end whether it
  /// ended well.
  void _trackRun(List<DownloadItem> items) {
    for (final i in items) {
      if (i.isText || i.pending != null) continue;
      if (i.entry.state == DownloadEntryState.active) _runIds.add(i.id);
    }
  }

  /// Nothing to show (or the switch is off): ends the activity. The run ends
  /// with a finished title shown for a few seconds only when every title of
  /// the run finished; a cancel, a failure or the switch ends it at once.
  Future<void> _quiet(
    List<DownloadItem> items, {
    required bool on,
    required bool leftover,
  }) async {
    _trackRun(items);
    LiveActivityState? last;
    if (on && _active && _runIds.isNotEmpty) {
      final byId = {for (final i in items) i.id: i};
      final finished = <DownloadItem>[];
      var allFinished = true;
      for (final id in _runIds) {
        final now = byId[id];
        if (now != null && now.entry.state == DownloadEntryState.finished) {
          finished.add(now);
        } else {
          allFinished = false;
        }
      }
      if (allFinished && finished.isNotEmpty) {
        finished.sort(
          (a, b) => (a.entry.finishedAt ?? a.entry.updatedAt).compareTo(
            b.entry.finishedAt ?? b.entry.updatedAt,
          ),
        );
        last = LiveActivityState(
          title: finished.last.entry.title,
          phase: LiveActivityPhase.finished,
          bytesDone: finished.last.totalBytes,
          totalBytes: finished.last.totalBytes,
          entryId: finished.last.id,
        );
      }
    }
    if (_active || leftover) await platform.end(last);
    _active = false;
    _shown = null;
    _startedAt = null;
    _dismissed = false;
    _runIds.clear();
    _availability = null;
  }

  /// Waits until everything asked so far reached the platform (tests).
  @visibleForTesting
  Future<void> get settled => _queue;

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _subscription?.cancel();
    _subscription = null;
    await _commandSubscription?.cancel();
    _commandSubscription = null;
  }
}
