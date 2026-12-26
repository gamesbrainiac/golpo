import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/download_notifier_providers.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/downloads/transfer_engine_selection.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the Android queue-summary notification runs (task 3.27): on
/// Android with the native engine only (the rule of
/// [useNativeTransferEngine]: on by default, off with
/// `GOLPO_NATIVE_TRANSFER=0`). The platform is read from `dart:io`, as the engine selection
/// does, so widget tests never start it unless they override this.
final androidProgressNotificationEnabledProvider = Provider<bool>(
  (ref) =>
      !kIsWeb &&
      Platform.isAndroid &&
      ref.watch(nativeTransferEngineBuilderProvider) != null,
);

/// The bridge between the queue and the native notification, started once
/// the download pipeline exists; null when not enabled. [DownloadsStarter]
/// keeps it listened. Cancel from the notification opens the Downloads tab
/// and the tab's own confirmation ("Cancel Dracula?") on the root
/// navigator; nothing is cancelled unless the user confirms.
final androidProgressNotificationProvider =
    FutureProvider<AndroidProgressNotificationBridge?>((ref) async {
      if (!ref.watch(androidProgressNotificationEnabledProvider)) return null;
      await ref.watch(downloadsCompositionProvider.future);
      final switches = await ref.watch(
        downloadNotificationSettingsProvider.future,
      );
      final navigatorKey = ref.read(rootNavigatorKeyProvider);
      final bridge = AndroidProgressNotificationBridge(
        controller: ref.watch(downloadsControllerProvider),
        platform: ChannelQueueNotificationPlatform(),
        clock: ref.read(downloadsClockProvider),
        progressOn: () => switches.isOn(DownloadNotificationType.progress),
        confirmCancel: (title) async {
          final context = navigatorKey.currentContext;
          if (context == null || !context.mounted) return false;
          GoRouter.maybeOf(context)?.go(AppRoutes.downloads);
          return confirmCancelDownload(context, title);
        },
      );
      // Opening the app gives back the Android 15 foreground time.
      final lifecycle = AppLifecycleListener(
        onResume: () => unawaited(bridge.foregrounded()),
      );
      ref.onDispose(() {
        lifecycle.dispose();
        unawaited(bridge.dispose());
      });
      bridge.start();
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(bridge.foregrounded());
      }
      return bridge;
    });
