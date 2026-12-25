/// The iOS notification posted after the sleep timer paused playback
/// (add-playback task 4.11).
library;

import 'dart:async';

import 'local_notifier.dart';
import 'playback_engine.dart';
import 'playback_state.dart';
import 'sleep_timer.dart';
import 'sleep_timer_countdown.dart';
import 'sleep_timer_notifications.dart';

/// The longest book title put in the notification; longer ones are cut.
const int sleepPausedTitleLimit = 80;

/// The body when the book has no usable title.
const String sleepPausedFallbackBody = 'Playback paused';

/// Posts one notification when the sleep timer has paused playback, and
/// removes it again.
///
/// **Words.** Title "Sleep timer paused", body the book's title, which reads
/// "Sleep timer paused Dracula". Nothing else is ever in it: no path, URL,
/// plugin id or position. The title is made plain (control characters and
/// runs of blanks collapse) and cut at [sleepPausedTitleLimit].
///
/// **When.** Once per expiry, when the timer is expired and the engine has
/// stopped playing (the fade has finished and the expiry action ran), and
/// only while the app is in the background ([inForeground] false): in the
/// foreground the player itself shows the pause. A second fire (after a
/// shake or tap resumed playback) posts again under the same id, so there is
/// never more than one. No sound, no badge and passive delivery (never a
/// banner that lights the screen at night).
///
/// **When it goes.** Playback starts again (any reason), the timer is
/// started anew or cancelled, or the app is opened ([appOpened]). The
/// "Sleep timer" switch and the permission are [SleepTimerNotifications]'s
/// rules: off or refused posts nothing and never prompts.
///
/// **Tap.** The payload is [sleepTimerNotificationPayload]: the app's tap
/// router opens the player on the loaded book without playing.
final class SleepTimerPausedNotice {
  /// Starts following [timer] and [engine].
  SleepTimerPausedNotice({
    required this.timer,
    required this.engine,
    required this.notifications,
    this.inForeground = _never,
  }) {
    _timerSub = timer.states.listen((_) => _sync());
    _engineSub = engine.states.listen((_) => _sync());
    _sync();
  }

  /// The timer followed.
  final SleepTimer timer;

  /// The engine whose pause is announced.
  final PlaybackEngine engine;

  /// Where notifications go.
  final SleepTimerNotifications notifications;

  /// Whether the app is in the foreground now.
  final bool Function() inForeground;

  static bool _never() => false;

  late final StreamSubscription<SleepTimerState> _timerSub;
  late final StreamSubscription<PlaybackState> _engineSub;
  Future<void> _queue = Future.value();
  bool _shown = false;
  bool _disposed = false;

  // The expiry that was already announced or decided on, so one expiry makes
  // at most one post.
  bool _handled = false;

  /// Completes when everything asked so far has reached the notifier.
  Future<void> get settled => _queue;

  /// The notification for [bookTitle].
  static LocalNotification notificationFor(String? bookTitle) =>
      LocalNotification(
        id: sleepTimerNotificationId,
        channel: sleepTimerChannel,
        title: 'Sleep timer paused',
        body: _plain(bookTitle) ?? sleepPausedFallbackBody,
        payload: sleepTimerNotificationPayload,
        silent: true,
        passive: true,
      );

  void _sync() {
    if (_disposed) return;
    final expired = timer.state.status == SleepTimerStatus.expired;
    final stopped =
        !engine.state.isPlaying &&
        engine.state.status != PlaybackStatus.loading;
    if (!expired) {
      _handled = false;
      _remove();
      return;
    }
    if (engine.state.isPlaying) {
      // Playing again after the expiry (shake, tap or the user): it is gone.
      _handled = false;
      _remove();
      return;
    }
    if (!stopped || _handled) return;
    _handled = true;
    if (inForeground()) return;
    final note = notificationFor(engine.state.book?.title);
    _shown = true;
    _enqueue(() => notifications.post(note));
  }

  /// The app was opened (brought to the foreground): the notification has
  /// done its job.
  void appOpened() => _remove();

  void _remove() {
    if (!_shown) return;
    _shown = false;
    _enqueue(notifications.cancel);
  }

  void _enqueue(Future<Object?> Function() job) {
    _queue = _queue.then((_) => job()).catchError((Object _) => null);
  }

  /// Stops following and removes the notification.
  Future<void> dispose() async {
    if (_disposed) return;
    _remove();
    _disposed = true;
    await _timerSub.cancel();
    await _engineSub.cancel();
    await _queue;
  }
}

String? _plain(String? text) {
  if (text == null) return null;
  final clean = text
      .replaceAll(
        RegExp(
          r'[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2066-\u2069]',
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (clean.isEmpty) return null;
  if (clean.length <= sleepPausedTitleLimit) return clean;
  return '${clean.substring(0, sleepPausedTitleLimit - 1).trimRight()}…';
}
