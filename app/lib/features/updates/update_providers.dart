/// Where the app gets its [UpdateChecker] (add-open-distribution design D8,
/// task 2.8). Task 2.9 watches [updateCheckerProvider] from the banner, the
/// About row and the start-up check; nothing here schedules a check.
///
/// Open edition only. In a store build [updateChecksCompiledIn] is the
/// compile-time constant false: [updateCheckerProvider] answers null before
/// it reads any other provider, so no transport, settings store or checker
/// is ever made and no request can be sent; the code past that line is dead
/// and can be tree-shaken. In an open build without a valid
/// `GOLPO_RELEASES_REPO` it is null too.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/updates/releases_transport.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_checker.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_core/golpo_core.dart'
    show DriftSettingsStore, SettingsStore;

/// The releases repository (`owner/name`) of this build: the
/// `GOLPO_RELEASES_REPO` define, never read in a store build. Tests of the
/// open edition override it.
final updateReleasesRepoProvider = Provider<String?>(
  (ref) => updateChecksCompiledIn ? golpoReleasesRepo : null,
);

/// The transport of the check. Tests override it with a fake.
final releasesTransportProvider = Provider<ReleasesTransport>(
  (ref) => SecureReleasesTransport(),
);

/// The settings store the checker keeps its throttle in. Tests override it.
final updateSettingsProvider = FutureProvider<SettingsStore>(
  (ref) async =>
      DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
);

/// The clock of the checker. Tests override it.
final updateClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// This build's [UpdateChecker], or null when the build has none (store
/// builds, or no valid releases repository).
final updateCheckerProvider = FutureProvider<UpdateChecker?>(
  buildUpdateChecker,
);

/// The checker for [flavour] (default: this build's), or null. A store
/// [flavour] gives null without reading anything, as does every store
/// build, where [updateChecksCompiledIn] is false at compile time.
Future<UpdateChecker?> buildUpdateChecker(
  Ref ref, {
  Flavour flavour = golpoFlavour,
}) async {
  if (!updateChecksCompiledIn) return null;
  if (flavour != Flavour.open) return null;
  final repo = ref.watch(updateReleasesRepoProvider);
  if (repo == null || !releasesRepoPattern.hasMatch(repo)) return null;
  final transport = ref.watch(releasesTransportProvider);
  final installedVersion = ref.watch(appInfoProvider).version;
  final clock = ref.watch(updateClockProvider);
  final settings = ref.watch(updateSettingsProvider.future);
  return UpdateChecker(
    releasesRepo: repo,
    transport: transport,
    settings: await settings,
    installedVersion: installedVersion,
    clock: clock,
  );
}
