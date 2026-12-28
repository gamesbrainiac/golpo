import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/audio_output/play_on_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart'
    show BuildContext, Semantics, SizedBox, ValueKey, Widget;

import 'play_on_fakes.dart';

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

  /// The local notifications: granted, nothing real is ever posted.
  final FakeLocalNotifier notifier = FakeLocalNotifier();

  /// The Nearby devices permission: not required, so tests that open the
  /// picker see no explanation unless they set a status.
  final FakeNearbyDevicesPermissionPort nearby =
      FakeNearbyDevicesPermissionPort();

  /// The audio output route: the phone speaker until a scenario moves it.
  final FakeOutputRouteSource routes = FakeOutputRouteSource();

  /// The local outputs the "Play on" picker lists: the phone, current.
  final FakeLocalOutputPort localOutputs = FakeLocalOutputPort(const [
    LocalOutput(id: 'phone', route: OutputRoute.phoneSpeaker, isCurrent: true),
  ]);

  /// The speaker behind every Cast session: up to 2.0×, files of an hour.
  late final SimulatedCastReceiver speaker = SimulatedCastReceiver(
    clock,
    defaultDuration: const Duration(hours: 1),
  );

  /// The Cast speakers the picker lists.
  late final FakeCastClient cast = FakeCastClient(receiver: speaker);

  /// Where the speaker gets the files (no server in widget tests).
  final FakeRemoteMediaAddresses addresses = FakeRemoteMediaAddresses();

  /// Whether the speaker gets the files from the app's real file server
  /// instead (on loopback; not for widget tests).
  bool realFileServer = false;

  /// The phone's place on Wi-Fi, for the real file server.
  final FakeLocalNetworkMonitor network = FakeLocalNetworkMonitor();

  /// The Cast client that drives discovery while the picker is open; none
  /// (the host's behaviour) unless a test sets one.
  CastClient? castDiscovery;

  /// The system media volume behind the picker's volume control.
  final FakeSystemVolumePort volume = FakeSystemVolumePort();

  /// The volume a scenario noted before it moved the control.
  double? volumeBefore;

  /// The platform whose rules the picker follows.
  OutputPlatform platform = OutputPlatform.android;

  /// How many times the iOS "AirPlay and Bluetooth" button asked the system
  /// route picker to open.
  int systemPickerOpens = 0;
}

/// Key of [fakeRoutePickerView], the stand-in for the native view.
const fakeRoutePickerViewKey = ValueKey('fake-route-picker-view');

/// The stand-in for the invisible `AVRoutePickerView`: a transparent box that
/// would swallow no touch in a test, with a semantics label of its own so a
/// test sees whether the button leaks it to the accessibility tree.
Widget fakeRoutePickerView(BuildContext context) => Semantics(
  label: 'native view',
  child: const SizedBox.expand(key: fakeRoutePickerViewKey),
);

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
    localNotifierProvider.overrideWithValue(player.notifier),
    outputRouteSourceProvider.overrideWithValue(player.routes),
    localOutputPortProvider.overrideWithValue(player.localOutputs),
    castClientProvider.overrideWithValue(player.castDiscovery),
    remoteTransportProvider.overrideWithValue(player.cast),
    if (!player.realFileServer)
      remoteMediaAddressesProvider.overrideWithValue(player.addresses),
    localNetworkMonitorProvider.overrideWithValue(player.network),
    systemVolumePortProvider.overrideWithValue(player.volume),
    nearbyDevicesPermissionPortProvider.overrideWithValue(player.nearby),
    outputPlatformProvider.overrideWithValue(player.platform),
    routePickerViewBuilderProvider.overrideWithValue(fakeRoutePickerView),
    systemRoutePickerOpenerProvider.overrideWithValue(() async {
      player.systemPickerOpens++;
      return false;
    }),
    playbackFileExistsProvider.overrideWithValue(
      (path) async => !player.missingFiles.any(path.endsWith),
    ),
  ];
}
