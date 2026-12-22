/// Persistence of the global playback settings the engine reads.
library;

import 'playback_speed.dart';
import 'skip_interval.dart';
import 'sleep_timer_window.dart';
import 'smart_rewind_policy.dart';

/// The global playback settings, kept across restarts.
///
/// The one place for playback settings: the library keeps them in its
/// `playback_settings` table (`DriftPlaybackSettingsStore`). Volume boost is
/// global (spec: "applies to all books until changed"), not per book.
abstract interface class PlaybackSettingsStore {
  /// The global default speed; 1.0x when never set.
  Future<PlaybackSpeed> defaultSpeed();

  /// Saves [speed] as the global default.
  Future<void> setDefaultSpeed(PlaybackSpeed speed);

  /// Whether volume boost is on; off when never set. The value is kept even
  /// where the platform has no boost (the engine ignores it there).
  Future<bool> volumeBoost();

  /// Saves the boost switch.
  Future<void> setVolumeBoost({required bool on});

  /// The smart rewind policy (enabled and step table); the standard table
  /// when never set.
  Future<SmartRewindPolicy> smartRewind();

  /// Saves [policy].
  Future<void> setSmartRewind(SmartRewindPolicy policy);

  /// The skip back interval; [defaultSkipBack] when never set.
  Future<Duration> skipBack();

  /// Saves the skip back interval. Throws [ArgumentError] unless
  /// [isAllowedSkipInterval].
  Future<void> setSkipBack(Duration interval);

  /// The skip forward interval; [defaultSkipForward] when never set.
  Future<Duration> skipForward();

  /// Saves the skip forward interval. Throws [ArgumentError] unless
  /// [isAllowedSkipInterval].
  Future<void> setSkipForward(Duration interval);

  /// Whether other apps' audio keeps playing when a book starts; off when
  /// never set.
  Future<bool> mixWithOthers();

  /// Saves the mixing switch.
  Future<void> setMixWithOthers({required bool on});

  /// Whether the next book starts when a book ends (queue first, then the
  /// folder's next book); on when never set.
  Future<bool> autoPlayNext();

  /// Saves the auto-play switch.
  Future<void> setAutoPlayNext({required bool on});

  /// Whether starting playback adds an automatic bookmark; on when never
  /// set.
  Future<bool> autoBookmarkOnPlay();

  /// Saves the on-play switch.
  Future<void> setAutoBookmarkOnPlay({required bool on});

  /// Whether a skip or seek of more than the skip interval adds an
  /// automatic bookmark at the position left; on when never set.
  Future<bool> autoBookmarkOnSkip();

  /// Saves the on-skip switch.
  Future<void> setAutoBookmarkOnSkip({required bool on});

  /// Whether the sleep timer fades the volume over its last 30 seconds; on
  /// when never set.
  Future<bool> sleepFadeOut();

  /// Saves the fade-out switch.
  Future<void> setSleepFadeOut({required bool on});

  /// Whether a shake extends the sleep timer or resumes playback after it
  /// fired; on when never set. A tap on the extend action works either way.
  Future<bool> shakeToExtend();

  /// Saves the shake-to-extend switch.
  Future<void> setShakeToExtend({required bool on});

  /// Whether the sleep timer may post notifications (the "Sleep timer"
  /// notification type); on when never set.
  Future<bool> sleepTimerNotifications();

  /// Saves the "Sleep timer" notification switch.
  Future<void> setSleepTimerNotifications({required bool on});

  /// The sleep timer's auto-activate window; off (22:00 to 06:00, 30
  /// minutes) when never set.
  Future<SleepTimerWindow> sleepAutoWindow();

  /// Saves the auto-activate window.
  Future<void> setSleepAutoWindow(SleepTimerWindow window);

  /// Whether the notification permission was ever asked for; false when
  /// never set. Asked once, ever (see `NotificationPermissionPolicy`).
  Future<bool> notificationPermissionAsked();

  /// Records that the permission prompt was shown.
  Future<void> setNotificationPermissionAsked();

  /// Whether the "Play on" picker already explained the Nearby devices
  /// permission and the listener answered (Allow or Not now); false when
  /// never set. Explained once, ever (task 7.21).
  Future<bool> nearbyDevicesAnswered();

  /// Records that the Nearby devices explanation was answered.
  Future<void> setNearbyDevicesAnswered();
}

/// A [PlaybackSettingsStore] in memory, for tests and as the engine's
/// fallback.
final class InMemoryPlaybackSettingsStore implements PlaybackSettingsStore {
  /// Creates a store holding [initial] as the default speed.
  InMemoryPlaybackSettingsStore([PlaybackSpeed initial = PlaybackSpeed.normal])
    : _speed = initial;

  PlaybackSpeed _speed;
  bool _boost = false;
  SmartRewindPolicy _rewind = SmartRewindPolicy.standard();
  Duration _skipBack = defaultSkipBack;
  Duration _skipForward = defaultSkipForward;
  bool _mix = false;
  bool _autoPlay = true;
  bool _bookmarkOnPlay = true;
  bool _bookmarkOnSkip = true;
  bool _sleepFade = true;
  bool _shakeToExtend = true;
  bool _sleepNotifications = true;
  SleepTimerWindow _autoWindow = const SleepTimerWindow();
  bool _asked = false;
  bool _nearbyAnswered = false;

  @override
  Future<PlaybackSpeed> defaultSpeed() async => _speed;

  @override
  Future<void> setDefaultSpeed(PlaybackSpeed speed) async => _speed = speed;

  @override
  Future<bool> volumeBoost() async => _boost;

  @override
  Future<void> setVolumeBoost({required bool on}) async => _boost = on;

  @override
  Future<SmartRewindPolicy> smartRewind() async => _rewind;

  @override
  Future<void> setSmartRewind(SmartRewindPolicy policy) async =>
      _rewind = policy;

  @override
  Future<Duration> skipBack() async => _skipBack;

  @override
  Future<void> setSkipBack(Duration interval) async =>
      _skipBack = checkSkipInterval(interval);

  @override
  Future<Duration> skipForward() async => _skipForward;

  @override
  Future<void> setSkipForward(Duration interval) async =>
      _skipForward = checkSkipInterval(interval);

  @override
  Future<bool> mixWithOthers() async => _mix;

  @override
  Future<void> setMixWithOthers({required bool on}) async => _mix = on;

  @override
  Future<bool> autoPlayNext() async => _autoPlay;

  @override
  Future<void> setAutoPlayNext({required bool on}) async => _autoPlay = on;

  @override
  Future<bool> autoBookmarkOnPlay() async => _bookmarkOnPlay;

  @override
  Future<void> setAutoBookmarkOnPlay({required bool on}) async =>
      _bookmarkOnPlay = on;

  @override
  Future<bool> autoBookmarkOnSkip() async => _bookmarkOnSkip;

  @override
  Future<void> setAutoBookmarkOnSkip({required bool on}) async =>
      _bookmarkOnSkip = on;

  @override
  Future<bool> sleepFadeOut() async => _sleepFade;

  @override
  Future<void> setSleepFadeOut({required bool on}) async => _sleepFade = on;

  @override
  Future<SleepTimerWindow> sleepAutoWindow() async => _autoWindow;

  @override
  Future<void> setSleepAutoWindow(SleepTimerWindow window) async =>
      _autoWindow = window;

  @override
  Future<bool> shakeToExtend() async => _shakeToExtend;

  @override
  Future<void> setShakeToExtend({required bool on}) async =>
      _shakeToExtend = on;

  @override
  Future<bool> sleepTimerNotifications() async => _sleepNotifications;

  @override
  Future<void> setSleepTimerNotifications({required bool on}) async =>
      _sleepNotifications = on;

  @override
  Future<bool> notificationPermissionAsked() async => _asked;

  @override
  Future<void> setNotificationPermissionAsked() async => _asked = true;

  @override
  Future<bool> nearbyDevicesAnswered() async => _nearbyAnswered;

  @override
  Future<void> setNearbyDevicesAnswered() async => _nearbyAnswered = true;
}
