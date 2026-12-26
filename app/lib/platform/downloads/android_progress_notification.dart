/// The Dart side of the Android queue-summary progress notification (task
/// 3.27 of add-search-and-downloads; design D13 and D16).
///
/// The notification itself is native (`QueueNotifications.kt`): it is the
/// foreground notification of the transfer workers (type `dataSync`), so it
/// lives as long as they do, with or without the app's UI. This side owns
/// what it says, because it owns the queue: [buildQueueSummary] turns the
/// Downloads list into one summary (current title, percent, bytes, time left,
/// number queued, the "Download progress" switch) and
/// [AndroidProgressNotificationBridge] sends it, at most twice a second, and
/// removes it when nothing transfers any more. The buttons come back here:
/// Pause pauses every active transfer and offers Resume, Resume resumes what
/// Pause paused, and Cancel opens the Downloads tab with the cancel
/// confirmation, so nothing is cancelled before the user confirms. All three
/// act through the [DownloadsController], the same path as the Downloads
/// tab, so the database and the engine always agree.
///
/// Used only with the native Android engine (on by default on Android;
/// `GOLPO_NATIVE_TRANSFER=0` builds without it); the Dart engine runs in the
/// foreground and posts no progress notification.
///
/// Text rule: titles and counts only (the lock screen shows them). Nothing
/// here ever reads a URL; the native side drops anything link-like again.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo/features/downloads/download_rate_tracker.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/outside_app_text.dart';
import 'package:golpo/platform/downloads/download_progress_surface.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo_core/golpo_core.dart';

/// The queue event channel `DownloadsChannel.kt` answers (separate from the
/// transfer events, whose one listener is the transfer engine).
const androidQueueEventsName = 'me.nafiulis.golpo/downloads/queue_events';

/// What a notification button asks for.
enum QueueNotificationCommand {
  pause,
  resume,
  confirmCancel;

  /// The command named [wire], or null.
  static QueueNotificationCommand? parse(Object? wire) {
    for (final c in values) {
      if (c.name == wire) return c;
    }
    return null;
  }
}

/// One button tap: its command, the entry it is for (Cancel) and, for a
/// Pause done by the engine while no app listened, the transfers it paused.
@immutable
final class QueueNotificationAction {
  const QueueNotificationAction(
    this.command, {
    this.entryId,
    this.transferIds = const [],
  });

  final QueueNotificationCommand command;
  final String? entryId;
  final List<String> transferIds;

  /// Reads a channel map; null when it is not one.
  static QueueNotificationAction? fromChannel(Object? raw) {
    if (raw is! Map) return null;
    final command = QueueNotificationCommand.parse(raw['action']);
    if (command == null) return null;
    final entry = raw['entryId'];
    final ids = raw['ids'];
    return QueueNotificationAction(
      command,
      entryId: entry is String && _entryId.hasMatch(entry) ? entry : null,
      transferIds: [
        if (ids is List)
          for (final id in ids)
            if (id is String && _transferId.hasMatch(id)) id,
      ],
    );
  }

  static final _entryId = RegExp(
    '^[A-Za-z0-9_-]{1,${DownloadLimits.maxEntryIdLength}}\$',
  );
  static final _transferId = RegExp(
    '^[A-Za-z0-9_-]{1,${DownloadLimits.maxEntryIdLength}}/[0-9]{1,3}\$',
  );

  @override
  String toString() => 'QueueNotificationAction(${command.name})';
}

/// One summary of the queue, as sent to the notification.
@immutable
final class AndroidQueueSummary {
  const AndroidQueueSummary({
    required this.progressOn,
    this.title = '',
    this.entryId,
    this.percent,
    this.text = '',
    this.queued = 0,
    this.paused = false,
    this.limited = false,
    this.spoken = '',
  });

  /// The "Download progress" switch. Off: the minimal notification Android
  /// requires of the foreground service, and no title is even sent.
  final bool progressOn;

  /// The current title.
  final String title;

  /// The entry of the current title.
  final String? entryId;

  /// Percent of the current title, or null when its size is unknown (the bar
  /// is then indeterminate).
  final int? percent;

  /// The line under the title: "42% · 210 MB of 500 MB · 12 min left ·
  /// 2 queued".
  final String text;

  /// Titles waiting behind the active ones.
  final int queued;

  /// The whole notification as one sentence for a screen reader, with sizes
  /// and times in words: "Downloading Dracula, 42 percent, 210 megabytes of
  /// 500 megabytes, 12 minutes left, 2 queued".
  final String spoken;

  /// Everything was paused from the notification: its button is "Resume".
  final bool paused;

  /// Android ended the foreground time; the transfers go on when it allows.
  final bool limited;

  /// The notification's first button.
  String get actionLabel => paused ? 'Resume' : 'Pause';

  /// The channel map `QueueSummary.fromChannel` reads. Every text passes the
  /// one rule for what shows outside the app ([OutsideAppText]); an empty
  /// one stays empty (the notification's own words stand in for it).
  Map<String, Object?> toChannel() => {
    'progress': progressOn,
    'title': title.isEmpty ? '' : OutsideAppText.title(title),
    'entryId': entryId,
    'percent': percent,
    'text': text.isEmpty ? '' : OutsideAppText.line(text),
    'queued': queued,
    'paused': paused,
    'limited': limited,
    'spoken': spoken.isEmpty ? '' : OutsideAppText.line(spoken),
  };

  @override
  bool operator ==(Object other) =>
      other is AndroidQueueSummary &&
      other.progressOn == progressOn &&
      other.title == title &&
      other.entryId == entryId &&
      other.percent == percent &&
      other.text == text &&
      other.queued == queued &&
      other.paused == paused &&
      other.limited == limited &&
      other.spoken == spoken;

  @override
  int get hashCode => Object.hash(
    progressOn,
    title,
    entryId,
    percent,
    text,
    queued,
    paused,
    limited,
    spoken,
  );

  @override
  String toString() => 'AndroidQueueSummary($title, $text, paused: $paused)';
}

/// The summary of [items], or null when the notification should go: no
/// audiobook entry transfers and none was paused from the notification.
/// Text entries are quiet (spec "Text entries are quiet") and pending
/// acquisitions are not downloads yet, so neither counts. [timeLeft] gives
/// an active entry's estimate ([DownloadRateTracker.remaining]).
AndroidQueueSummary? buildQueueSummary(
  List<DownloadItem> items, {
  required bool progressOn,
  Duration? Function(DownloadItem item)? timeLeft,
  Set<String> pausedByNotification = const {},
  bool limited = false,
}) {
  final audiobooks = [
    for (final i in items)
      if (!i.isText && i.pending == null) i,
  ];
  final active = [
    for (final i in audiobooks)
      if (i.entry.state == DownloadEntryState.active) i,
  ];
  final queued = audiobooks
      .where(
        (i) =>
            i.entry.state == DownloadEntryState.queued ||
            i.entry.state == DownloadEntryState.waiting,
      )
      .length;
  final paused = active.isEmpty;
  final DownloadItem current;
  if (active.isNotEmpty) {
    current = active.first;
  } else {
    final stopped = audiobooks.where(
      (i) =>
          i.entry.state == DownloadEntryState.paused &&
          pausedByNotification.contains(i.id),
    );
    if (stopped.isEmpty || !progressOn) return null;
    current = stopped.first;
  }
  if (!progressOn) {
    return AndroidQueueSummary(progressOn: false, limited: limited);
  }
  final known = !current.sizeUnknown;
  final left = paused ? null : timeLeft?.call(current);
  final parts = [
    if (paused) 'Paused',
    if (known) '${current.percent}%',
    if (known) DownloadsText.bytesOf(current.bytesDone, current.totalBytes),
    if (left != null) DownloadsText.timeLeft(left),
    if (queued > 0) '$queued queued',
  ];
  final shownTitle = OutsideAppText.title(current.entry.title);
  final spoken = [
    '${paused ? DownloadsText.paused : DownloadsText.downloading} $shownTitle',
    if (known) '${current.percent} percent',
    DownloadsText.spoken(
      known
          ? DownloadsText.bytesOf(current.bytesDone, current.totalBytes)
          : DownloadsText.soFar(current.bytesDone),
    ),
    if (left != null) DownloadsText.timeLeftSpoken(left),
    if (queued > 0) '$queued queued',
  ].join(', ');
  return AndroidQueueSummary(
    progressOn: true,
    spoken: spoken,
    title: shownTitle,
    entryId: current.id,
    percent: known ? current.percent : null,
    text: parts.join(' · '),
    queued: queued,
    paused: paused,
    limited: limited,
  );
}

/// What the bridge needs of the platform. [ChannelQueueNotificationPlatform]
/// in the app; a fake in tests.
abstract interface class QueueNotificationPlatform {
  /// Shows [summary] (one notification for the whole queue).
  Future<void> publish(AndroidQueueSummary summary);

  /// Removes the notification.
  Future<void> clear();

  /// The app is in the foreground (Android gives back the foreground time).
  Future<void> foregrounded();

  /// The buttons tapped while no app listened, oldest first, once.
  Future<List<QueueNotificationAction>> takePendingActions();

  /// The buttons tapped while the app listens.
  Stream<QueueNotificationAction> get actions;

  /// Transfer ids Android stopped at the foreground time limit.
  Stream<String> get timeLimits;
}

/// [QueueNotificationPlatform] over `DownloadsChannel.kt`.
final class ChannelQueueNotificationPlatform
    implements QueueNotificationPlatform {
  ChannelQueueNotificationPlatform({
    MethodChannel? channel,
    Stream<Object?>? events,
  }) : _channel = channel ?? const MethodChannel(nativeDownloadsChannelName),
       _events =
           events ??
           const EventChannel(androidQueueEventsName).receiveBroadcastStream();

  final MethodChannel _channel;
  final Stream<Object?> _events;

  Future<Object?> _call(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on Object catch (e) {
      debugPrint('Golpo: queue notification: $method: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<void> publish(AndroidQueueSummary summary) =>
      _call('summary', summary.toChannel());

  @override
  Future<void> clear() => _call('clearSummary');

  @override
  Future<void> foregrounded() => _call('foregrounded');

  @override
  Future<List<QueueNotificationAction>> takePendingActions() async {
    final raw = await _call('takeQueueActions');
    return [
      if (raw is List)
        for (final item in raw) ?QueueNotificationAction.fromChannel(item),
    ];
  }

  @override
  Stream<QueueNotificationAction> get actions => _events
      .where((e) => e is Map && e['type'] == 'queueAction')
      .map(QueueNotificationAction.fromChannel)
      .where((a) => a != null)
      .cast<QueueNotificationAction>()
      .handleError((Object e) {
        debugPrint('Golpo: queue notification events: ${e.runtimeType}');
      });

  @override
  Stream<String> get timeLimits => _events
      .where((e) => e is Map && e['type'] == 'timeLimit' && e['id'] is String)
      .map((e) => (e! as Map)['id'] as String)
      .handleError((Object _) {});
}

/// Keeps the notification in step with the queue and runs its buttons. See
/// the library comment. [start] once; [dispose] when the app scope goes.
final class AndroidProgressNotificationBridge
    implements DownloadProgressSurface {
  /// [progressOn] reads the "Download progress" switch; [confirmCancel]
  /// shows the Downloads tab and asks "Cancel <title>?" (true: confirmed).
  AndroidProgressNotificationBridge({
    required this.controller,
    required this.platform,
    required this.clock,
    required this.progressOn,
    required this.confirmCancel,
  });

  final DownloadsController controller;
  final QueueNotificationPlatform platform;
  final Clock clock;
  final Future<bool> Function() progressOn;
  final Future<bool> Function(String title) confirmCancel;

  final _tracker = DownloadRateTracker();
  final _pausedByNotification = <String>{};
  final _subscriptions = <StreamSubscription<Object?>>[];
  List<DownloadItem>? _items;
  final _firstItems = Completer<void>();
  bool _limited = false;
  bool _disposed = false;

  // Throttle (design D16: at most two updates a second).
  DateTime? _sentAt;
  Timer? _timer;
  AndroidQueueSummary? _shown;
  bool _cleared = true;
  Future<void> _queue = Future<void>.value();

  /// Entries the notification's Pause paused (what Resume resumes).
  Set<String> get pausedByNotification =>
      Set.unmodifiable(_pausedByNotification);

  /// Starts listening to the queue and to the buttons, then runs the buttons
  /// tapped while no app listened (once the queue is known).
  @override
  void start() {
    _subscriptions
      ..add(controller.items.listen(_onItems))
      ..add(platform.actions.listen((a) => unawaited(handle(a))))
      ..add(
        platform.timeLimits.listen((_) {
          _limited = true;
          _refresh();
        }),
      );
    unawaited(_runPending());
  }

  Future<void> _runPending() async {
    final pending = await platform.takePendingActions();
    if (pending.isEmpty) return;
    await _firstItems.future;
    for (final action in pending) {
      await handle(action);
    }
  }

  /// The app is in the foreground again.
  @override
  Future<void> foregrounded() async {
    _limited = false;
    await platform.foregrounded();
    _refresh();
  }

  void _onItems(List<DownloadItem> items) {
    _items = items;
    for (final i in items) {
      _tracker.observe(i);
    }
    _tracker.retainOnly({for (final i in items) i.id});
    // Forget pauses the user has since undone (resumed, cancelled).
    _pausedByNotification.removeWhere(
      (id) => !items.any(
        (i) => i.id == id && i.entry.state == DownloadEntryState.paused,
      ),
    );
    if (!_firstItems.isCompleted) _firstItems.complete();
    _refresh();
  }

  /// Runs one button.
  Future<void> handle(QueueNotificationAction action) async {
    if (_disposed) return;
    switch (action.command) {
      case QueueNotificationCommand.pause:
        await _pause(action.transferIds);
      case QueueNotificationCommand.resume:
        await _resume();
      case QueueNotificationCommand.confirmCancel:
        await _confirmCancel(action.entryId);
    }
  }

  /// Pauses every active audiobook transfer; with [transferIds] (paused by
  /// the engine while no app listened) those entries too, whatever their
  /// state now, so the reconciler's automatic resume does not undo it.
  Future<void> _pause(List<String> transferIds) async {
    final items = _items ?? const <DownloadItem>[];
    final fromEngine = {for (final id in transferIds) id.split('/').first};
    final ids = [
      for (final i in items)
        if (!i.isText &&
            i.pending == null &&
            (i.entry.state == DownloadEntryState.active ||
                (fromEngine.contains(i.id) &&
                    i.entry.state != DownloadEntryState.preparing &&
                    i.entry.state != DownloadEntryState.finished &&
                    i.entry.state != DownloadEntryState.needsAttention)))
          i.id,
    ];
    _pausedByNotification.addAll(ids);
    for (final id in ids) {
      await _guard(() => controller.pause(id));
    }
  }

  Future<void> _resume() async {
    final ids = List.of(_pausedByNotification);
    _pausedByNotification.clear();
    for (final id in ids) {
      await _guard(() => controller.resume(id));
    }
    _refresh();
  }

  Future<void> _confirmCancel(String? entryId) async {
    final items = _items ?? const <DownloadItem>[];
    // The entry the button was for, else the one the summary shows.
    final id =
        entryId ??
        buildQueueSummary(
          items,
          progressOn: true,
          pausedByNotification: _pausedByNotification,
        )?.entryId;
    final item = items.where((i) => i.id == id).firstOrNull;
    if (item == null || item.isText || item.pending != null) return;
    if (item.entry.state == DownloadEntryState.finished) return;
    if (await confirmCancel(item.entry.title)) {
      await _guard(() => controller.cancel(item.id));
    }
  }

  Future<void> _guard(Future<void> Function() act) async {
    try {
      await act();
    } on Object catch (e) {
      debugPrint('Golpo: queue notification action: ${e.runtimeType}');
    }
  }

  void _refresh() {
    if (_disposed) return;
    final at = _sentAt;
    final now = clock.now();
    final wait = at == null
        ? Duration.zero
        : DownloadsPolicy.progressInterval - now.difference(at);
    if (wait > Duration.zero) {
      _timer ??= clock.schedule(wait, () {
        _timer = null;
        _send();
      });
      return;
    }
    _send();
  }

  void _send() {
    if (_disposed) return;
    _sentAt = clock.now();
    // Sent in order: a clear never overtakes the summary before it.
    _queue = _queue.then((_) async {
      final items = _items;
      if (items == null || _disposed) return;
      bool on;
      try {
        on = await progressOn();
      } on Object {
        on = true;
      }
      final summary = buildQueueSummary(
        items,
        progressOn: on,
        timeLeft: _tracker.remaining,
        pausedByNotification: _pausedByNotification,
        limited: _limited,
      );
      if (summary == null) {
        if (_cleared) return;
        _cleared = true;
        _shown = null;
        await platform.clear();
        return;
      }
      if (!_cleared && summary == _shown) return;
      _cleared = false;
      _shown = summary;
      await platform.publish(summary);
    });
  }

  /// Waits until everything sent so far reached the platform (tests).
  @visibleForTesting
  Future<void> get settled => _queue;

  /// The notification is the transfers' own: nothing changes in the background.
  @override
  void backgrounded() {}

  /// Stops listening; the notification stays with the transfers it shows.
  @override
  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
  }
}
