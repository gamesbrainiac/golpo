/// What the update banner, the About rows and the switch show, and what
/// their buttons do (add-open-distribution design D8, task 2.9). Open
/// edition only: in a store build [updateControllerProvider] answers
/// [UpdateStatus.none] before it reads any other provider.
///
/// Nothing here runs a check unless the "Check for updates" switch is on: the
/// start-up check is made once when the controller is first read, "Check now"
/// is refused while the switch is off, and turning the switch off clears the
/// answer and sends nothing.
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/updates/release_version.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_check_state.dart';
import 'package:golpo/features/updates/update_download.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/platform/device_abis/device_abis.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';

/// Which ABIs the device supports. Tests override it with a fake.
final deviceAbisProvider = Provider<DeviceAbis>((ref) => ChannelDeviceAbis());

/// Turns a stored UTC time into the time shown. Tests override it so a
/// golden does not depend on the time zone of the machine.
final updateLocalTimeProvider = Provider<DateTime Function(DateTime)>(
  (ref) =>
      (time) => time.toLocal(),
);

/// What the update controls show.
final class UpdateStatus {
  const UpdateStatus({
    this.hasChecker = false,
    this.enabled = true,
    this.checking = false,
    this.result,
    this.manual = false,
    this.lastChecked,
    this.dismissedTag,
  });

  /// A build with no update check (a store build, or no releases
  /// repository): no banner, no rows, no switch.
  static const none = UpdateStatus();

  /// Whether this build has an update check to show controls for.
  final bool hasChecker;

  /// The "Check for updates" switch.
  final bool enabled;

  /// A check is running.
  final bool checking;

  /// What the last check found; null before one ran or while off.
  final UpdateCheckState? result;

  /// The last check was the user's "Check now".
  final bool manual;

  /// When the last request was sent (UTC), if ever.
  final DateTime? lastChecked;

  /// The tag whose banner was dismissed.
  final String? dismissedTag;

  /// The newer release found, or null.
  UpdateAvailable? get available {
    final r = result;
    return enabled && r is UpdateAvailable ? r : null;
  }

  /// Whether the banner shows: a newer release the user did not dismiss.
  bool get bannerVisible {
    final a = available;
    return a != null && a.version.tag != dismissedTag;
  }

  UpdateStatus copyWith({
    bool? enabled,
    bool? checking,
    UpdateCheckState? result,
    bool clearResult = false,
    bool? manual,
    DateTime? lastChecked,
    String? dismissedTag,
  }) => UpdateStatus(
    hasChecker: hasChecker,
    enabled: enabled ?? this.enabled,
    checking: checking ?? this.checking,
    result: clearResult ? null : result ?? this.result,
    manual: manual ?? this.manual,
    lastChecked: lastChecked ?? this.lastChecked,
    dismissedTag: dismissedTag ?? this.dismissedTag,
  );
}

/// The controller of the update controls.
final updateControllerProvider =
    AsyncNotifierProvider<UpdateController, UpdateStatus>(UpdateController.new);

/// Reads the switch, runs the start-up check when it is on, and answers the
/// buttons.
class UpdateController extends AsyncNotifier<UpdateStatus> {
  @override
  Future<UpdateStatus> build() async {
    if (!updateChecksCompiledIn) return UpdateStatus.none;
    // iOS updates through AltStore: no request, no controls.
    if (defaultTargetPlatform != TargetPlatform.android) {
      return UpdateStatus.none;
    }
    final checker = await ref.watch(updateCheckerProvider.future);
    if (checker == null) return UpdateStatus.none;
    final settings = await ref.watch(updateSettingsProvider.future);
    final enabled = await _enabled();
    final dismissed = await _quiet(
      () => settings.getString(UpdateControlKeys.dismissed),
    );
    final base = UpdateStatus(
      hasChecker: true,
      enabled: enabled,
      dismissedTag: dismissed,
      lastChecked: await _lastAttempt(),
    );
    if (!enabled) return base;
    final result = await checker.check();
    return base.copyWith(result: result, lastChecked: await _lastAttempt());
  }

  Future<bool> _enabled() async {
    final settings = await ref.read(updateSettingsProvider.future);
    return await _quiet(() => settings.getBool(UpdateControlKeys.enabled)) ??
        true;
  }

  Future<DateTime?> _lastAttempt() async {
    final settings = await ref.read(updateSettingsProvider.future);
    final millis = await _quiet(
      () => settings.getInt(UpdateCheckKeys.lastAttempt),
    );
    if (millis == null || millis < 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  static Future<T?> _quiet<T>(Future<T?> Function() read) async {
    try {
      return await read();
    } on Object {
      return null;
    }
  }

  /// "Check now": one check that skips the 24-hour throttle. Does nothing
  /// while the switch is off or a check is running.
  Future<void> checkNow() async {
    final current = state.value;
    if (current == null || !current.hasChecker) return;
    if (!current.enabled || current.checking) return;
    state = AsyncData(current.copyWith(checking: true));
    final checker = await ref.read(updateCheckerProvider.future);
    if (checker == null) return;
    final result = await checker.check(manual: true);
    final latest = state.value ?? current;
    state = AsyncData(
      latest.copyWith(
        checking: false,
        result: result,
        manual: true,
        lastChecked: await _lastAttempt(),
      ),
    );
  }

  /// Sets the "Check for updates" switch. Off: nothing is asked again, also
  /// after a restart; on: a check is made now (the throttle still holds).
  Future<void> setEnabled({required bool enabled}) async {
    final current = state.value;
    if (current == null || !current.hasChecker) return;
    final settings = await ref.read(updateSettingsProvider.future);
    await settings.setBool(UpdateControlKeys.enabled, enabled);
    if (enabled) {
      ref.invalidateSelf();
      return;
    }
    state = AsyncData(
      current.copyWith(enabled: false, clearResult: true, checking: false),
    );
  }

  /// Hides the banner of [version] (a newer version shows it again).
  Future<void> dismiss(ReleaseVersion version) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(dismissedTag: version.tag));
    final settings = await ref.read(updateSettingsProvider.future);
    try {
      await settings.setString(UpdateControlKeys.dismissed, version.tag);
    } on Object {
      // The banner stays hidden until the next start.
    }
  }

  /// The Download action: hands the APK of [update] for this device's ABI to
  /// the system browser. False when nothing was opened.
  Future<bool> download(UpdateAvailable update) async {
    final repo = ref.read(updateReleasesRepoProvider);
    if (!updateChecksCompiledIn || repo == null) return false;
    final abis = await ref.read(deviceAbisProvider).supportedAbis();
    final address = updateDownloadAddress(
      repo: repo,
      version: update.version,
      supported: abis,
    );
    return openUpdateDownload(
      address,
      repo: repo,
      launcher: ref.read(externalLinkLauncherProvider),
    );
  }
}
