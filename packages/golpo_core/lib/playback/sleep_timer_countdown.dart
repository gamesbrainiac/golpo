/// The Android countdown notification of the sleep timer (add-playback task
/// 4.10).
library;

import 'dart:async';

import 'local_notifier.dart';
import 'playback_engine.dart';
import 'playback_state.dart';
import 'sleep_timer.dart';
import 'sleep_timer_notifications.dart';

/// The countdown starts when this much time is left.
const Duration sleepCountdownWindow = Duration(minutes: 5);

/// The notification is refreshed this often until the last minute (design:
/// a notification updated every second drains the battery).
const Duration sleepCountdownCadence = Duration(seconds: 15);

/// In the last minute the notification is refreshed every second, but only
/// while the screen is on.
const Duration sleepCountdownFastWindow = Duration(minutes: 1);

/// What "Add 10 min" adds.
const Duration sleepCountdownAdd = Duration(minutes: 10);

/// The spoken and shown text of the "Add 10 min" button. Written out in full
/// because a screen reader reads a notification button's text as it is (the
/// platform offers no separate description for it): "Add 10 minutes".
const String sleepAddLabel = 'Add 10 minutes';

/// The text of the "Turn off" button, in full for the same reason.
const String sleepOffLabel = 'Turn off sleep timer';

/// The id of the "Add 10 min" button. Never a link (see the app's tap
/// router, which accepts only `/...` shapes) and handled in the background.
const String sleepAddActionId = 'sleep-timer:add-10';

/// The id of the "Turn off" button.
const String sleepOffActionId = 'sleep-timer:turn-off';

/// The payload of the notification body: a tap opens the player.
const String sleepTimerNotificationPayload = 'sleep-timer';

/// Whether [id] is one of the sleep timer buttons.
bool isSleepTimerActionId(String? id) =>
    id == sleepAddActionId || id == sleepOffActionId;

/// Shows, refreshes and removes the sleep timer's countdown notification and
/// handles its two buttons.
///
/// **When it shows.** While the timer runs and playback counts (playing,
/// waiting for a download, or briefly buffering) and 5 minutes or less are
/// left. Once shown it stays through "Add 10 min" (the countdown just reads
/// the longer time). It is removed when the timer ends, is turned off or
/// cancelled, or playback stops or pauses. The "Sleep timer" switch and the
/// permission are [SleepTimerNotifications]'s rules.
///
/// **Cadence.** It posts when the text the user would see changes at the
/// design's rhythm: every 15 seconds, and every second in the last minute
/// while [screenOn] says the screen is on. Updates replace the notification
/// (same id) and never make a sound.
///
/// **Buttons.** [sleepAddLabel] adds [sleepCountdownAdd] through
/// [SleepTimer.addTime]; [sleepOffLabel] cancels the timer (playback goes on).
/// Both arrive on [actions] (the notifier's taps) and run here, in the
/// isolate of the timer and the audio handler, with no screen involved.
final class SleepTimerCountdown {
  /// Starts following [timer].
  SleepTimerCountdown({
    required this.timer,
    required this.engine,
    required this.notifications,
    required Stream<LocalNotificationTap> actions,
    this.screenOn = _always,
  }) {
    _timerSub = timer.states.listen((_) => _sync());
    _engineSub = engine.states.listen((_) => _sync());
    _actionSub = actions.listen(_onTap);
    _sync();
  }

  /// The timer followed.
  final SleepTimer timer;

  /// The playback engine (its status says whether playback stopped).
  final PlaybackEngine engine;

  /// Where notifications go.
  final SleepTimerNotifications notifications;

  /// Whether the screen is on (read at every refresh).
  final bool Function() screenOn;

  static bool _always() => true;

  late final StreamSubscription<SleepTimerState> _timerSub;
  late final StreamSubscription<PlaybackState> _engineSub;
  late final StreamSubscription<LocalNotificationTap> _actionSub;
  Future<void> _queue = Future.value();
  int? _shownKey;
  bool _disposed = false;

  /// Completes when everything asked so far has reached the notifier.
  Future<void> get settled => _queue;

  void _onTap(LocalNotificationTap tap) {
    switch (tap.actionId) {
      case sleepAddActionId:
        timer.addTime(sleepCountdownAdd);
      case sleepOffActionId:
        timer.cancel();
    }
  }

  bool _counts() {
    final status = engine.state.status;
    return timer.state.counting ||
        status == PlaybackStatus.buffering ||
        status == PlaybackStatus.waiting;
  }

  void _sync() {
    if (_disposed) return;
    final state = timer.state;
    final visible =
        state.isRunning &&
        _counts() &&
        (_shownKey != null || state.remaining <= sleepCountdownWindow);
    if (!visible) {
      if (_shownKey == null) return;
      _shownKey = null;
      _enqueue(notifications.cancel);
      return;
    }
    final remaining = state.remaining;
    final fast = remaining <= sleepCountdownFastWindow && screenOn();
    final key = fast
        ? -_ceilDiv(remaining, const Duration(seconds: 1))
        : _ceilDiv(remaining, sleepCountdownCadence);
    if (key == _shownKey) return;
    _shownKey = key;
    final note = _notification(remaining);
    _enqueue(() => notifications.post(note));
  }

  void _enqueue(Future<Object?> Function() job) {
    _queue = _queue.then((_) => job()).catchError((Object _) => null);
  }

  /// The notification for [remaining].
  static LocalNotification _notification(Duration remaining) =>
      LocalNotification(
        id: sleepTimerNotificationId,
        channel: sleepTimerChannel,
        title: 'Sleep timer',
        body: sleepCountdownText(remaining),
        payload: sleepTimerNotificationPayload,
        actions: const [
          LocalNotificationAction(
            id: sleepAddActionId,
            label: sleepAddLabel,
            opensApp: false,
          ),
          LocalNotificationAction(
            id: sleepOffActionId,
            label: sleepOffLabel,
            opensApp: false,
          ),
        ],
      );

  /// Stops following and removes the notification.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _timerSub.cancel();
    await _engineSub.cancel();
    await _actionSub.cancel();
    if (_shownKey != null) {
      _shownKey = null;
      _enqueue(notifications.cancel);
    }
    await _queue;
  }
}

int _ceilDiv(Duration a, Duration unit) =>
    (a.inMicroseconds + unit.inMicroseconds - 1) ~/ unit.inMicroseconds;

/// The countdown as a screen reader says it, with the time in words:
/// "5 minutes left", "1 minute left", "45 seconds left", "1 hour 5 minutes
/// left" or "2 hours left". Whole minutes are rounded up, and seconds are
/// used in the last minute. Plain text: no digits as symbols, no colons.
String sleepCountdownText(Duration remaining) {
  if (remaining < const Duration(minutes: 1)) {
    final seconds = _ceilDiv(
      remaining,
      const Duration(seconds: 1),
    ).clamp(1, 59);
    return seconds == 1 ? '1 second left' : '$seconds seconds left';
  }
  final minutes = _ceilDiv(remaining, const Duration(minutes: 1));
  if (minutes < 60) {
    return minutes == 1 ? '1 minute left' : '$minutes minutes left';
  }
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  final hourText = hours == 1 ? '1 hour' : '$hours hours';
  if (rest == 0) return '$hourText left';
  final restText = rest == 1 ? '1 minute' : '$rest minutes';
  return '$hourText $restText left';
}
