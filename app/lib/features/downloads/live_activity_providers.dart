import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/download_notifier_providers.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/player/player_navigation.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/golpo_core.dart';

/// Whether the iOS Live Activity runs (task 3.32): on iOS only. The platform
/// is read from `dart:io`, as the engine selection does, so widget tests
/// never start it unless they override this. With either transfer engine: the
/// Dart engine only runs while the app does, and the activity follows it.
final liveActivityEnabledProvider = Provider<bool>(
  (ref) => !kIsWeb && Platform.isIOS,
);

/// What talks to the Runner; tests override it with a fake.
final liveActivityPlatformProvider = Provider<LiveActivityPlatform>(
  (ref) => ChannelLiveActivityPlatform(),
);

/// True once the platform said no activity can ever be shown by this install
/// (the extension is not in the app: sideloading tools often remove it). The
/// app then shows progress in the app only; Settings hides what promises
/// more. False until known, and on every platform but iOS.
final liveActivityUnsupportedProvider =
    NotifierProvider<LiveActivityUnsupportedNotifier, bool>(
      LiveActivityUnsupportedNotifier.new,
    );

/// Holder of [liveActivityUnsupportedProvider].
class LiveActivityUnsupportedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  /// The platform answered `unsupported`.
  void markUnsupported() => state = true;
}

/// The queue the Live Activity follows, once the download pipeline exists.
/// Tests override it with a scripted queue.
final liveActivityQueueProvider = FutureProvider<DownloadsController>((
  ref,
) async {
  await ref.watch(downloadsCompositionProvider.future);
  return ref.watch(downloadsControllerProvider);
});

/// The bridge between the queue and the Live Activity, started once the
/// download pipeline exists; null when not enabled. [DownloadsStarter] keeps
/// it listened. The same place and shape as the Android notification's
/// bridge: the queue does not know which one it feeds.
final liveActivityProvider = FutureProvider<LiveActivityBridge?>((ref) async {
  if (!ref.watch(liveActivityEnabledProvider)) return null;
  final queue = await ref.watch(liveActivityQueueProvider.future);
  final switches = await ref.watch(downloadNotificationSettingsProvider.future);
  final navigatorKey = ref.read(rootNavigatorKeyProvider);
  GoRouter? router() {
    final context = navigatorKey.currentContext;
    return context == null || !context.mounted
        ? null
        : GoRouter.maybeOf(context);
  }

  final bridge = LiveActivityBridge(
    controller: queue,
    platform: ref.watch(liveActivityPlatformProvider),
    clock: ref.read(downloadsClockProvider),
    progressOn: () => switches.isOn(DownloadNotificationType.progress),
    // The island's Cancel opens the Downloads tab and the tab's own question
    // ("Cancel Dracula?"); nothing is cancelled unless the user confirms.
    confirmCancel: (title) async {
      final context = navigatorKey.currentContext;
      if (context == null || !context.mounted) return false;
      GoRouter.maybeOf(context)?.go(AppRoutes.downloads);
      return confirmCancelDownload(context, title);
    },
    play: (bookId) async {
      final result = await ref.read(bookLauncherProvider).resume(bookId);
      final r = router();
      if (result == BookLaunchResult.opened && r != null) showPlayerRoute(r);
    },
    openDownloads: () async => router()?.go(AppRoutes.downloads),
    onUnsupported: () {
      if (ref.mounted) {
        ref.read(liveActivityUnsupportedProvider.notifier).markUnsupported();
      }
    },
    foreground:
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused,
  );
  final lifecycle = AppLifecycleListener(
    onResume: () => unawaited(bridge.foregrounded()),
    onHide: bridge.backgrounded,
  );
  // A switch changed in Settings: look at it now, not at the next update.
  ref.listen(downloadNotificationSwitchEpochProvider, (_, _) {
    bridge.recheck();
  });
  ref.onDispose(() {
    lifecycle.dispose();
    unawaited(bridge.dispose());
  });
  bridge.start();
  unawaited(bridge.probe());
  return bridge;
});
