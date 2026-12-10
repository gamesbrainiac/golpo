import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

/// The playback fakes of one test: a [FakeClock] that only moves when a
/// test advances it, and a [FakeAudioBackend] on it whose files last an hour
/// (like the books `TestLibrary.addBook` seeds).
class TestPlayer {
  final FakeClock clock = FakeClock();

  late final FakeAudioBackend backend = FakeAudioBackend(
    clock,
    defaultDuration: const Duration(hours: 1),
    maxVolume: 2,
  );

  /// File names (as stored, for example `a.mp3`) the book source reports as
  /// missing on disk.
  final Set<String> missingFiles = {};

  /// The notification permission: already granted, so tests that play never
  /// open a prompt.
  final FakeNotificationPermissionPort permission =
      FakeNotificationPermissionPort(NotificationPermissionStatus.granted);

  /// The audio output route: the phone speaker until a scenario moves it.
  final FakeOutputRouteSource routes = FakeOutputRouteSource();
}

TestPlayer? _current;

/// The playback fakes of the running test, created on first use.
TestPlayer get testPlayer {
  if (_current == null) {
    final player = _current = TestPlayer();
    addTearDown(() {
      _current = null;
      player.clock.cancelAllTimers();
    });
  }
  return _current!;
}

/// The provider overrides that put [testPlayer] under the app: no
/// just_audio player, no audio session, no real timers, and files that exist
/// unless listed in [TestPlayer.missingFiles]. Part of `libraryOverrides`.
List<Override> playerOverrides() {
  final player = testPlayer;
  return [
    audioBackendProvider.overrideWithValue(player.backend),
    playbackClockProvider.overrideWithValue(player.clock),
    notificationPermissionPortProvider.overrideWithValue(player.permission),
    outputRouteSourceProvider.overrideWithValue(player.routes),
    playbackFileExistsProvider.overrideWithValue(
      (path) async => !player.missingFiles.any(path.endsWith),
    ),
  ];
}
