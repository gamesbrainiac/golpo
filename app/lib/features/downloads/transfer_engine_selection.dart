/// Which transfer engine the download pipeline uses (tasks 3.16 and 3.17
/// of add-search-and-downloads, design D8), when enabled (see
/// [nativeTransferEngineBuilderProvider]): on Android the WorkManager engine
/// ([AndroidTransferEngine]), so transfers go on in a `dataSync` foreground
/// service while the app is in the background; on iOS the background
/// `URLSession` engine ([IosTransferEngine]), so the system moves the bytes
/// also while the app is suspended or not running. Everywhere else (hosts,
/// every host test), on iOS without the flag and on Android built with the
/// flag off: none, and the composition uses the Dart `HttpRangeEngine` in
/// the foreground.
///
/// The platform is read from `dart:io` ([Platform.isAndroid],
/// [Platform.isIOS]), never from `defaultTargetPlatform`, which widget tests
/// set to Android. Host tests run on macOS or Linux, so they keep the Dart
/// engine unless they override this provider; a device journey that must use
/// the Dart engine overrides it with `null`.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/downloads/android_transfer_engine.dart';
import 'package:golpo/platform/downloads/ios_transfer_engine.dart';

/// The native engine of this platform, or null for the Dart engine. The
/// Android engine asks for the notification permission at the first
/// download through the same once-ever policy as the first play (PLY-409),
/// never waiting for the answer; the iOS engine asks nothing (iOS asks at
/// the first download through the `DownloadNotifier`, task 3.26).
///
/// The rule is [useNativeTransferEngine], the only place that reads the
/// flag: ON by default on Android (owner decision of 2026-12-26, task 3.45;
/// `--dart-define=GOLPO_NATIVE_TRANSFER=0` or `=false` builds without it);
/// on iOS OFF unless built with `=1` or `=true` (the engine has not run on
/// an iPhone yet). One flag for both platforms.
final nativeTransferEngineBuilderProvider =
    Provider<NativeTransferEngineBuilder?>((ref) {
      final android = !kIsWeb && Platform.isAndroid;
      final ios = !kIsWeb && Platform.isIOS;
      if (!useNativeTransferEngine(
        android: android,
        ios: ios,
        flag: nativeTransferFlag,
      )) {
        return null;
      }
      if (ios) return IosTransferEngine.builder();
      return AndroidTransferEngine.builder(
        askNotificationPermission: ref.read(notificationPermissionAskProvider),
      );
    });

/// The build's `GOLPO_NATIVE_TRANSFER` define (empty when not given).
const nativeTransferFlag = String.fromEnvironment('GOLPO_NATIVE_TRANSFER');

/// Whether the native engine runs; the one rule, with the platform passed in
/// so it is tested for both platforms on any host.
///
/// - Android: on for an empty [flag] and for `1` or `true`; off only for `0`
///   or `false`. Any other value (a typo such as `off` or `TRUE`) counts as
///   not given, so the engine stays on: the default wins unless the build
///   says "no" in one of the two exact ways.
/// - iOS: on only for `1` or `true`; every other value, empty or not, is off.
/// - Any other platform: never.
bool useNativeTransferEngine({
  required String flag,
  bool android = false,
  bool ios = false,
}) {
  final off = flag == '0' || flag == 'false';
  final on = flag == '1' || flag == 'true';
  if (android) return !off;
  if (ios) return on;
  return false;
}
