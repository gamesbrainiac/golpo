import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/audio_output/remote_volume_keys.dart';
import 'package:golpo/features/downloads/notification_routing.dart';
import 'package:golpo/features/library/import/import_announcements.dart';
import 'package:golpo/features/library/import/incoming_files_hook.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/player/notification_taps.dart';
import 'package:golpo/features/player/playback_restore.dart';
import 'package:golpo/features/player/player_lifecycle.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/shell/app_router.dart';
import 'package:golpo/shell/keyboard_dismissal.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The application root: themed [MaterialApp.router] over the tab shell.
class GolpoApp extends ConsumerStatefulWidget {
  const GolpoApp({super.key, this.initialLocation = AppRoutes.library});

  /// Where the router starts; the library on a normal launch.
  final String initialLocation;

  @override
  ConsumerState<GolpoApp> createState() => _GolpoAppState();
}

class _GolpoAppState extends ConsumerState<GolpoApp> {
  late final GoRouter _router = buildRouter(
    initialLocation: widget.initialLocation,
    navigatorKey: ref.read(rootNavigatorKeyProvider),
  );

  StreamSubscription<void>? _notificationTaps;
  StreamSubscription<void>? _linkTaps;

  @override
  void initState() {
    super.initState();
    _notificationTaps = openPlayerOnNotificationTaps(ref, _router);
    _linkTaps = routeNotificationTaps(ref, _router);
  }

  @override
  void dispose() {
    unawaited(_notificationTaps?.cancel());
    unawaited(_linkTaps?.cancel());
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Golpo',
      theme: GolpoTheme.light(),
      darkTheme: GolpoTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: _router,
      builder: (context, child) => KeyboardDismissal(
        child: PlayerLifecycleHook(
          child: PlaybackRestoreHook(
            child: IncomingFilesHook(
              child: WatchedFolderHook(
                child: RemoteVolumeKeys(
                  child: ImportAnnouncer(
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
