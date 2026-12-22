/// [PlaybackSettingsStore] on the library's `playback_settings` table.
library;

import 'package:drift/drift.dart';

import '../../library/db/library_database.dart';
import '../playback_settings_store.dart';
import '../playback_speed.dart';
import '../skip_interval.dart';
import '../sleep_timer_window.dart';
import '../smart_rewind_policy.dart';

/// Keys of the `playback_settings` table. Never rename one once shipped.
abstract final class PlaybackSettingKeys {
  /// Skip back interval in whole seconds (for example `15`).
  static const skipBackSeconds = 'skipBackSeconds';

  /// Skip forward interval in whole seconds (for example `30`).
  static const skipForwardSeconds = 'skipForwardSeconds';

  /// Global default speed in hundredths (for example `125`).
  static const defaultSpeedHundredths = 'defaultSpeedHundredths';

  /// Volume boost: `1` or `0`.
  static const volumeBoost = 'volumeBoost';

  /// The smart rewind policy as written by `SmartRewindPolicy.encode`.
  static const smartRewind = 'smartRewind';

  /// Mixing with other audio: `1` or `0`.
  static const mixWithOthers = 'mixWithOthers';

  /// Auto-play next book: `1` or `0`; absent means on.
  static const autoPlayNext = 'autoPlayNext';

  /// Automatic bookmark on play: `1` or `0`; absent means on.
  static const autoBookmarkOnPlay = 'autoBookmarkOnPlay';

  /// Automatic bookmark on long skips: `1` or `0`; absent means on.
  static const autoBookmarkOnSkip = 'autoBookmarkOnSkip';

  /// The sleep timer fade-out: `1` or `0`; absent means on.
  static const sleepFadeOut = 'sleepFadeOut';

  /// The sleep timer shake-to-extend: `1` or `0`; absent means on.
  static const shakeToExtend = 'shakeToExtend';

  /// The "Sleep timer" notification type: `1` or `0`; absent means on.
  static const sleepTimerNotifications = 'sleepTimerNotifications';

  /// The sleep timer auto-activate window: `enabled,start,end,minutes`
  /// (see `SleepTimerWindow.encode`); absent means off.
  static const sleepAutoWindow = 'sleepAutoWindow';

  /// The notification permission prompt was shown: `1` or absent.
  static const notificationPermissionAsked = 'notificationPermissionAsked';

  /// The Nearby devices explanation was answered: `1` or absent.
  static const nearbyDevicesAnswered = 'nearbyDevicesAnswered';
}

/// Keeps every global playback setting in `playback_settings`, a table the
/// `playback` library feature creates (see `playbackLibraryFeature`): open
/// the database with that feature registered before using this store.
///
/// Unreadable or out-of-range stored values read as the default, so a bad row
/// never blocks playback.
final class DriftPlaybackSettingsStore implements PlaybackSettingsStore {
  /// Creates the store on [db].
  const DriftPlaybackSettingsStore(this.db);

  /// The library database.
  final LibraryDatabase db;

  /// Every stored setting as key to text (for backups), sorted by key.
  Future<Map<String, String>> all() async => {
    for (final r
        in await db
            .customSelect(
              'SELECT key, value FROM playback_settings ORDER BY key',
            )
            .get())
      r.read<String>('key'): r.read<String>('value'),
  };

  Future<String?> _read(String key) async {
    final rows = await db
        .customSelect(
          'SELECT value FROM playback_settings WHERE key = ?',
          variables: [Variable.withString(key)],
        )
        .get();
    return rows.isEmpty ? null : rows.first.read<String>('value');
  }

  Future<void> _write(String key, String value) => db.customInsert(
    'INSERT INTO playback_settings (key, value) VALUES (?, ?) '
    'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
    variables: [Variable.withString(key), Variable.withString(value)],
  );

  Future<Duration> _readSkip(String key, Duration fallback) async {
    final seconds = int.tryParse(await _read(key) ?? '');
    if (seconds == null) return fallback;
    final interval = Duration(seconds: seconds);
    return isAllowedSkipInterval(interval) ? interval : fallback;
  }

  Future<void> _writeSkip(String key, Duration interval) =>
      _write(key, '${checkSkipInterval(interval).inSeconds}');

  @override
  Future<PlaybackSpeed> defaultSpeed() async {
    final hundredths = int.tryParse(
      await _read(PlaybackSettingKeys.defaultSpeedHundredths) ?? '',
    );
    return hundredths == null
        ? PlaybackSpeed.normal
        : PlaybackSpeed.fromHundredths(hundredths);
  }

  @override
  Future<void> setDefaultSpeed(PlaybackSpeed speed) =>
      _write(PlaybackSettingKeys.defaultSpeedHundredths, '${speed.hundredths}');

  @override
  Future<bool> volumeBoost() async =>
      await _read(PlaybackSettingKeys.volumeBoost) == '1';

  @override
  Future<void> setVolumeBoost({required bool on}) =>
      _write(PlaybackSettingKeys.volumeBoost, on ? '1' : '0');

  @override
  Future<SmartRewindPolicy> smartRewind() async {
    final text = await _read(PlaybackSettingKeys.smartRewind);
    if (text == null) return SmartRewindPolicy.standard();
    try {
      return SmartRewindPolicy.decode(text);
    } on FormatException {
      return SmartRewindPolicy.standard();
    }
  }

  @override
  Future<void> setSmartRewind(SmartRewindPolicy policy) =>
      _write(PlaybackSettingKeys.smartRewind, policy.encode());

  @override
  Future<Duration> skipBack() =>
      _readSkip(PlaybackSettingKeys.skipBackSeconds, defaultSkipBack);

  @override
  Future<void> setSkipBack(Duration interval) =>
      _writeSkip(PlaybackSettingKeys.skipBackSeconds, interval);

  @override
  Future<Duration> skipForward() =>
      _readSkip(PlaybackSettingKeys.skipForwardSeconds, defaultSkipForward);

  @override
  Future<void> setSkipForward(Duration interval) =>
      _writeSkip(PlaybackSettingKeys.skipForwardSeconds, interval);

  @override
  Future<bool> mixWithOthers() async =>
      await _read(PlaybackSettingKeys.mixWithOthers) == '1';

  @override
  Future<void> setMixWithOthers({required bool on}) =>
      _write(PlaybackSettingKeys.mixWithOthers, on ? '1' : '0');

  @override
  Future<bool> autoPlayNext() async =>
      await _read(PlaybackSettingKeys.autoPlayNext) != '0';

  @override
  Future<void> setAutoPlayNext({required bool on}) =>
      _write(PlaybackSettingKeys.autoPlayNext, on ? '1' : '0');

  @override
  Future<bool> autoBookmarkOnPlay() async =>
      await _read(PlaybackSettingKeys.autoBookmarkOnPlay) != '0';

  @override
  Future<void> setAutoBookmarkOnPlay({required bool on}) =>
      _write(PlaybackSettingKeys.autoBookmarkOnPlay, on ? '1' : '0');

  @override
  Future<bool> autoBookmarkOnSkip() async =>
      await _read(PlaybackSettingKeys.autoBookmarkOnSkip) != '0';

  @override
  Future<void> setAutoBookmarkOnSkip({required bool on}) =>
      _write(PlaybackSettingKeys.autoBookmarkOnSkip, on ? '1' : '0');

  @override
  Future<bool> sleepFadeOut() async =>
      await _read(PlaybackSettingKeys.sleepFadeOut) != '0';

  @override
  Future<void> setSleepFadeOut({required bool on}) =>
      _write(PlaybackSettingKeys.sleepFadeOut, on ? '1' : '0');

  @override
  Future<bool> shakeToExtend() async =>
      await _read(PlaybackSettingKeys.shakeToExtend) != '0';

  @override
  Future<void> setShakeToExtend({required bool on}) =>
      _write(PlaybackSettingKeys.shakeToExtend, on ? '1' : '0');

  @override
  Future<bool> sleepTimerNotifications() async =>
      await _read(PlaybackSettingKeys.sleepTimerNotifications) != '0';

  @override
  Future<void> setSleepTimerNotifications({required bool on}) =>
      _write(PlaybackSettingKeys.sleepTimerNotifications, on ? '1' : '0');

  @override
  Future<SleepTimerWindow> sleepAutoWindow() async =>
      SleepTimerWindow.decode(await _read(PlaybackSettingKeys.sleepAutoWindow));

  @override
  Future<void> setSleepAutoWindow(SleepTimerWindow window) =>
      _write(PlaybackSettingKeys.sleepAutoWindow, window.encode());

  @override
  Future<bool> notificationPermissionAsked() async =>
      await _read(PlaybackSettingKeys.notificationPermissionAsked) == '1';

  @override
  Future<void> setNotificationPermissionAsked() =>
      _write(PlaybackSettingKeys.notificationPermissionAsked, '1');

  @override
  Future<bool> nearbyDevicesAnswered() async =>
      await _read(PlaybackSettingKeys.nearbyDevicesAnswered) == '1';

  @override
  Future<void> setNearbyDevicesAnswered() =>
      _write(PlaybackSettingKeys.nearbyDevicesAnswered, '1');
}
