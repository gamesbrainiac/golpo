// The update check exists only in the open edition (add-open-distribution
// design D8, task 2.8): in a store build nothing about it is constructed or
// scheduled and no request is made.
//
// The gate runs this file twice: with the app suite (no defines, an open
// build) and again under the store defines (tools/test.sh):
//   flutter test test/features/updates/update_checker_store_build_test.dart \
//     --dart-define=GOLPO_FLAVOUR=store --dart-define=GOLPO_STORE_SAFE=true
// Every test holds in both builds; the "this build" tests prove the store
// build itself.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_checker.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoStoreSafe;

import '../../support/shell_harness.dart';
import '../../support/update_check_harness.dart';

/// Overrides that record whether the checker's parts were ever built and
/// every request the transport was asked to send.
final class _Recorder {
  final transport = FakeReleasesTransport();
  var transportBuilt = 0;
  var settingsBuilt = 0;
  var clockBuilt = 0;

  List<Override> get overrides => [
    ...appOverrides,
    appInfoProvider.overrideWithValue(
      const AppInfo(version: '1.0.0', buildNumber: '1'),
    ),
  ];

  /// The overrides for a whole-app pump, which sets the app info itself.
  List<Override> get appOverrides => [
    updateReleasesRepoProvider.overrideWithValue(testReleasesRepo),
    releasesTransportProvider.overrideWith((ref) {
      transportBuilt++;
      return transport;
    }),
    updateSettingsProvider.overrideWith((ref) async {
      settingsBuilt++;
      return MemorySettingsStore();
    }),
    updateClockProvider.overrideWith((ref) {
      clockBuilt++;
      return FakeClock().call;
    }),
  ];

  void expectNothingBuiltOrSent() {
    expect(transportBuilt, 0, reason: 'transport constructed');
    expect(settingsBuilt, 0, reason: 'settings store opened');
    expect(clockBuilt, 0, reason: 'clock read');
    expect(transport.requests, isEmpty, reason: 'request sent');
  }
}

final _asStore = FutureProvider<UpdateChecker?>(
  (ref) => buildUpdateChecker(ref, flavour: Flavour.store),
);

void main() {
  test('the compile-time switch follows the flavour', () {
    expect(updateChecksCompiledIn, golpoFlavour == Flavour.open);
    expect(updateChecksCompiledIn, !golpoStoreSafe);
  });

  test('a store flavour builds no checker and sends nothing', () async {
    final recorder = _Recorder();
    final container = ProviderContainer(overrides: recorder.overrides);
    addTearDown(container.dispose);

    expect(await container.read(_asStore.future), isNull);
    recorder.expectNothingBuiltOrSent();
  });

  test('this build has a checker only when it is the open edition', () async {
    final recorder = _Recorder();
    final container = ProviderContainer(overrides: recorder.overrides);
    addTearDown(container.dispose);

    final checker = await container.read(updateCheckerProvider.future);
    if (golpoFlavour == Flavour.store) {
      expect(checker, isNull);
      expect(container.read(updateReleasesRepoProvider), testReleasesRepo);
      recorder.expectNothingBuiltOrSent();
    } else {
      expect(checker, isNotNull);
      expect(recorder.transport.requests, isEmpty, reason: 'not scheduled');
    }
  });

  test('without an override the store build has no releases repository', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    if (golpoFlavour == Flavour.store) {
      expect(container.read(updateReleasesRepoProvider), isNull);
      expect(golpoReleasesRepo, isNull);
    }
  });

  testWidgets('starting the whole app makes no update request', (tester) async {
    final recorder = _Recorder();
    await pumpGolpoApp(
      tester,
      location: AppRoutes.settings,
      overrides: recorder.appOverrides,
    );
    await tester.pump(const Duration(seconds: 5));

    expect(recorder.transport.requests, isEmpty);
    if (golpoFlavour == Flavour.store) recorder.expectNothingBuiltOrSent();
  });
}
