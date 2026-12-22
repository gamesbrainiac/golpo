library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';

/// The one connectivity object of the app scope: Search, the downloads and
/// the acquisition flow all read it. Tests override it with a fake.
final platformConnectivityProvider = Provider<AppConnectivity>((ref) {
  final connectivity = PlatformConnectivity(
    source: const PluginConnectivitySource(),
    clock: ref.watch(playbackClockProvider),
  );
  unawaited(connectivity.start());
  ref.onDispose(() => unawaited(connectivity.dispose()));
  return connectivity;
});
