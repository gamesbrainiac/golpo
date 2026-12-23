/// Which transfer engine the download pipeline uses (tasks 3.16 and 3.17
/// of add-search-and-downloads, design D8), when enabled (see
/// [nativeTransferEngineBuilderProvider]): on Android the WorkManager engine
/// ([AndroidTransferEngine]), so transfers go on in a `dataSync` foreground
/// service while the app is in the background; on iOS the background
/// `URLSession` engine ([IosTransferEngine]), so the system moves the bytes
/// also while the app is suspended or not running. Everywhere else (hosts,
/// every test) and in every build without the flag: none, and the
/// composition uses the Dart `HttpRangeEngine` in the foreground.
///
/// The platform is read from `dart:io` ([Platform.isAndroid],
/// [Platform.isIOS]), never from `defaultTargetPlatform`, which widget tests
/// set to Android: tests keep the Dart engine unless they override this
/// provider.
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
/// OFF by default until it is proven on a device (SRD-316 failed on the
/// owner's tablet; SRD-317 has not run on an iPhone): only a build with
/// `--dart-define=GOLPO_NATIVE_TRANSFER=1` (or `=true`) uses it; every other
/// build keeps the Dart engine. One flag for both platforms.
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

/// Whether the native engine runs: on Android or iOS, and only when [flag]
/// is `1` or `true`.
bool useNativeTransferEngine({
  required String flag,
  bool android = false,
  bool ios = false,
}) => (android || ios) && (flag == '1' || flag == 'true');
