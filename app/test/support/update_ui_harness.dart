// The open edition's update controls on a running app, shared by the update UI
// test and the update BDD steps (add-open-distribution tasks 2.9 and 2.14): the
// fakes of the update check and what they recorded. Every request goes to a
// fake transport; nothing touches the network, a browser or a device.
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/updates/update_controller.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/features/updates/update_rows.dart';
import 'package:golpo/platform/device_abis/device_abis.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import 'outbound_requests.dart';
import 'shell_harness.dart';
import 'update_check_harness.dart';

const updateDownload150 =
    'https://github.com/$testReleasesRepo/releases/download/v1.5.0/';

final class UpdateLauncher implements ExternalLinkLauncher {
  final opened = <Uri>[];
  bool answer = true;

  @override
  Future<bool> open(Uri address) async {
    opened.add(address);
    return answer;
  }
}

final class UpdateAbis implements DeviceAbis {
  UpdateAbis(this.abis);
  final List<String> abis;

  @override
  Future<List<String>> supportedAbis() async => abis;
}

/// One app run: the fakes of the update check and what they recorded.
final class UpdateRig {
  UpdateRig({
    this.installed = '1.4.0',
    List<String> abis = const ['arm64-v8a', 'armeabi-v7a'],
    List<Object>? script,
  }) : transport = FakeReleasesTransport(
         script ?? [okJson(updateRelease('v1.5.0'))],
       ),
       abiLookup = UpdateAbis(abis);

  final String installed;
  final FakeReleasesTransport transport;
  final UpdateAbis abiLookup;
  final settings = MemorySettingsStore();
  final clock = FakeClock(DateTime.utc(2026, 12, 25, 8, 30));
  final launcher = UpdateLauncher();

  List<Override> get overrides => [
    updateReleasesRepoProvider.overrideWithValue(testReleasesRepo),
    releasesTransportProvider.overrideWithValue(transport),
    updateSettingsProvider.overrideWith((ref) async => settings),
    updateClockProvider.overrideWithValue(clock.call),
    deviceAbisProvider.overrideWithValue(abiLookup),
    updateLocalTimeProvider.overrideWithValue((time) => time),
  ];

  /// Pumps the app on [location] (the first pump is an app start).
  Future<void> start(
    WidgetTester tester, {
    String location = AppRoutes.library,
    bool dark = false,
  }) async {
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpGolpoApp(
      tester,
      location: location,
      appInfo: AppInfo(version: installed, buildNumber: '45'),
      overrides: overrides,
      quietUpdates: false,
      externalLinks: externalLinkLauncherProvider.overrideWithValue(launcher),
    );
  }

  /// Closes the app and starts it again on the same stored settings.
  Future<void> restart(WidgetTester tester, {String? location}) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await start(tester, location: location ?? AppRoutes.settings);
  }
}

Map<String, Object?> updateRelease(String tag, {String notes = updateNotes}) =>
    {'tag_name': tag, 'draft': false, 'prerelease': false, 'body': notes};

const updateNotes =
    '## What is new\n- Chapters can be renamed.\n- Sleep timer.\n';

Future<void> showUpdateRows(WidgetTester tester) async {
  // Not by dragging the middle of the list: at large text on a small screen
  // the banner lies over it.
  final row = find.byKey(updateCheckNowKey);
  final position = tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.bySubtype<ListView>(),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;
  while (row.evaluate().isEmpty && position.pixels < position.maxScrollExtent) {
    position.jumpTo(
      (position.pixels + 200).clamp(0, position.maxScrollExtent).toDouble(),
    );
    await tester.pump();
  }
  // The list builds a little past the screen: bring the rows fully in.
  await tester.ensureVisible(find.byKey(updateCheckNowKey));
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------
// The update BDD steps (task 2.14): one running app per scenario, shared by
// the steps of that scenario.

/// The app of the current scenario; the first step of a scenario replaces it.
late UpdateRig updateUiRig;

/// The requests that reached the releases fake before the step that counts.
int updateRequestsBefore = 0;

/// The screen reader of the scenario; the step that checks it disposes it.
late SemanticsHandle updateSemantics;

/// What left the process through `HttpClient` or a socket in this scenario.
OutboundRecorder? updateOutbound;

/// A new app run for a scenario: [installed] on [script], opened on [location].
Future<UpdateRig> startUpdateApp(
  WidgetTester tester, {
  String installed = '1.4.0',
  List<Object>? script,
  String location = AppRoutes.library,
}) async {
  final rig = updateUiRig = UpdateRig(installed: installed, script: script);
  await rig.start(tester, location: location);
  return rig;
}

String updateStatusText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(updateStatusKey)).data!;

/// A manual "Check now" in Settings: the status line it ends on.
Future<String> checkNowAndReadStatus(WidgetTester tester) async {
  await showUpdateRows(tester);
  await tester.tap(find.byKey(updateCheckNowKey));
  await tester.pumpAndSettle();
  return updateStatusText(tester);
}
