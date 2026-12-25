import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' as svc;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo/platform/audio/default_artwork.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path_provider/path_provider.dart';

/// Connects the media session to [engine]: registers the audio_service
/// handler once, then attaches it to [engine]. Returns null where there is
/// no media session (tests on the host, desktop) or when registering failed;
/// playback works without it (no notification, no lock-screen controls).
typedef MediaSessionConnector = Future<GolpoAudioHandler?> Function(
  PlaybackEngine engine,
);

/// Android notification channel id. Never change it: Android keeps a
/// channel's settings (importance, sound) once created, keyed by this id.
const String playbackChannelId = 'me.nafiulis.golpo.playback';

/// The channel's name in the system notification settings.
const String playbackChannelName = 'Playback';

/// The channel's description in the system notification settings.
const String playbackChannelDescription =
    'Shows the book that is playing, with play, pause and skip controls';

/// The small (status bar) icon: a white-on-transparent vector in
/// `app/android/app/src/main/res/drawable/`, kept in release builds by
/// `res/raw/keep.xml` (audio_service looks it up by name).
const String playbackNotificationIcon = 'drawable/ic_stat_golpo';

/// The audio_service configuration. Choices:
///
/// - `androidStopForegroundOnPause: true` with `androidNotificationOngoing:
///   false` (audio_service requires the pair): while playing the service is
///   in the foreground and its notification cannot be dismissed; when
///   paused the service leaves the foreground and the notification can be
///   swiped away (which stops the session, see
///   `GolpoAudioHandler.onNotificationDeleted`). The trade-off: Android may
///   kill a paused app in the background; positions are saved on pause, and
///   restoring after that is task 2.8.
/// - The channel is "Playback" (importance low, set by audio_service: no
///   sound, no pop-up), no badge.
/// - Tapping the notification (and the lock-screen card, through the
///   session activity) starts `MainActivity` with audio_service's click
///   action; `AudioService.notificationClicked` then fires and the app opens
///   the player (`notification_taps.dart`, task 2.11).
/// - Artwork is downscaled to 512 x 512 on Android, enough for the
///   notification and the lock screen without holding a full-size bitmap.
/// - [skipBack] and [skipForward] set the iOS skip buttons' preferred
///   intervals (their labels). audio_service reads them only here; a later
///   change is sent again by `GolpoAudioHandler.configureSkipIntervals`
///   (task 2.12). Android labels follow every change.
svc.AudioServiceConfig playbackServiceConfig({
  required Duration skipBack,
  required Duration skipForward,
}) => svc.AudioServiceConfig(
  androidNotificationChannelId: playbackChannelId,
  androidNotificationChannelName: playbackChannelName,
  androidNotificationChannelDescription: playbackChannelDescription,
  androidNotificationIcon: playbackNotificationIcon,
  androidNotificationOngoing: false,
  androidStopForegroundOnPause: true,
  androidNotificationClickStartsActivity: true,
  androidResumeOnClick: true,
  androidShowNotificationBadge: false,
  artDownscaleWidth: defaultArtworkSize,
  artDownscaleHeight: defaultArtworkSize,
  rewindInterval: skipBack,
  fastForwardInterval: skipForward,
);

/// audio_service's client channel (`MethodChannelAudioService`).
const MethodChannel _audioServiceChannel = MethodChannel(
  'com.ryanheise.audio_service.client.methods',
);

/// iOS: sends audio_service's `configure` call again with new skip
/// intervals (task 2.12). The iOS plugin keeps only `rewindInterval` and
/// `fastForwardInterval` from it (milliseconds, `AudioServicePlugin.m`
/// `configure`) and ignores the other keys; this is the same call
/// `AudioService.init` makes, which cannot run twice.
Future<void> configureIosSkipIntervals(
  Duration skipBack,
  Duration skipForward,
) => _audioServiceChannel.invokeMethod<void>('configure', {
  'config': {
    'rewindInterval': skipBack.inMilliseconds,
    'fastForwardInterval': skipForward.inMilliseconds,
  },
});

/// Whether this platform has a media session (Android and iOS devices; not
/// host tests or desktop).
bool get mediaSessionSupported =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

Future<GolpoAudioHandler>? _registered;

/// The default [MediaSessionConnector].
///
/// **Where `AudioService.init` runs and why.** Lazily, here, through
/// `mediaSessionProvider`, at whichever comes first in the process: the
/// restore of the last book after the first frame (task 2.8,
/// `playback_restore.dart`; only when a book was restored), or the first
/// book played (`playBook`). Both run after a book is loaded, so the skip
/// intervals are known, and never before the first frame: `init` binds the
/// service (a platform round trip, plus drawing the default artwork once),
/// which is work the startup path must not pay for. The package's README
/// calls it from `main` so that a media button can wake a killed app; that
/// is not needed for the press to arrive: when the media service starts the
/// process, audio_service queues the press natively until `init`, and
/// `GolpoAudioHandler` keeps it until the engine is attached (see
/// `GolpoAudioHandler.deliverPending`).
///
/// `init` may only run once per process, so the registration is memoised;
/// if it fails it stays failed (logged) and playback goes on without media
/// controls.
Future<GolpoAudioHandler?> connectAudioService(PlaybackEngine engine) async {
  if (!mediaSessionSupported) return null;
  try {
    final handler = await (_registered ??= _register(engine));
    await handler.attach(engine);
    return handler;
  } on Object catch (error, stack) {
    debugPrint('Media session unavailable: $error\n$stack');
    return null;
  }
}

Future<GolpoAudioHandler> _register(PlaybackEngine engine) async {
  final artwork = await _defaultArtwork();
  return svc.AudioService.init(
    builder: () => GolpoAudioHandler(
      platform: Platform.isIOS
          ? MediaSessionPlatform.ios
          : MediaSessionPlatform.android,
      defaultArtwork: artwork,
      bookmarks: true,
      configureSkipIntervals: Platform.isIOS ? configureIosSkipIntervals : null,
      appliedSkipBack: engine.skipBackInterval,
      appliedSkipForward: engine.skipForwardInterval,
    ),
    config: playbackServiceConfig(
      skipBack: engine.skipBackInterval,
      skipForward: engine.skipForwardInterval,
    ),
  );
}

Future<Uri?> _defaultArtwork() async {
  try {
    // Bounded: a slow first drawing must not delay the media session.
    final file = await ensureDefaultArtwork(
      await getApplicationSupportDirectory(),
    ).timeout(const Duration(seconds: 2));
    return file.uri;
  } on Object catch (error) {
    debugPrint('Default artwork unavailable: $error');
    return null;
  }
}
