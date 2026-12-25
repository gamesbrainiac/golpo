import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/download_notifier_providers.dart';
import 'package:golpo/features/downloads/download_outcome_notifications.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the finished and attention notifications run (task 3.29): on
/// Android and iOS, the platforms with notifications. The platform is read
/// from `dart:io` like the progress notification's, so widget tests start it
/// only when they override this.
final downloadOutcomeNotificationsEnabledProvider = Provider<bool>(
  (ref) => !kIsWeb && (Platform.isAndroid || Platform.isIOS),
);

/// Whether the app is on screen: nothing new is posted then.
final downloadNotificationsInForegroundProvider = Provider<bool Function()>(
  (ref) =>
      () => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
);

/// The watcher of the queue that posts the finished and attention
/// notifications; null when not enabled. [DownloadsStarter] keeps it
/// listened. It follows the controller, so it starts again (quietly, from
/// the queue as it then is) when the real pipeline replaces the unwired one.
final downloadOutcomeNotificationsProvider =
    FutureProvider<DownloadOutcomeNotifications?>((ref) async {
      if (!ref.watch(downloadOutcomeNotificationsEnabledProvider)) return null;
      final controller = ref.watch(downloadsControllerProvider);
      final notifier = await ref.watch(downloadNotifierProvider.future);
      final watcher = DownloadOutcomeNotifications(
        controller: controller,
        notifier: notifier,
        clock: ref.read(downloadsClockProvider),
        inForeground: ref.read(downloadNotificationsInForegroundProvider),
        taps: ref.read(localNotifierProvider).taps,
      );
      ref.onDispose(() => unawaited(watcher.dispose()));
      watcher.start();
      return watcher;
    });
