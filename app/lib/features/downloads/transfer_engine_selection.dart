/// Which transfer engine the download pipeline uses (task 3.16 of
/// add-search-and-downloads, design D8): on Android the WorkManager engine
/// ([AndroidTransferEngine]), so transfers go on in a `dataSync` foreground
/// service while the app is in the background; everywhere else (iOS until
/// task 3.17, hosts, every test) none, and the composition uses the Dart
/// `HttpRangeEngine` in the foreground.
///
/// The platform is read from `dart:io` ([Platform.isAndroid]), never from
/// `defaultTargetPlatform`, which widget tests set to Android: tests keep
/// the Dart engine unless they override this provider.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/downloads/android_transfer_engine.dart';

/// The native engine of this platform, or null for the Dart engine. The
/// Android engine asks for the notification permission at the first
/// download through the same once-ever policy as the first play (PLY-409),
/// never waiting for the answer.
final nativeTransferEngineBuilderProvider =
    Provider<NativeTransferEngineBuilder?>((ref) {
      if (kIsWeb || !Platform.isAndroid) return null;
      return AndroidTransferEngine.builder(
        askNotificationPermission: ref.read(notificationPermissionAskProvider),
      );
    });
