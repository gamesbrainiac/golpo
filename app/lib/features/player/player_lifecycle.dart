import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Tells the playback engine about the app's lifecycle so the position is
/// saved when the app leaves the screen: `paused` and `hidden` call
/// `PlaybackEngine.onAppPaused`, `detached` calls `onAppDetached`. Playback
/// itself is not touched. Does nothing until the engine exists (it is never
/// created from here).
class PlayerLifecycleHook extends ConsumerStatefulWidget {
  const PlayerLifecycleHook({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PlayerLifecycleHook> createState() =>
      _PlayerLifecycleHookState();
}

// A binding observer rather than an AppLifecycleListener: the listener
// asserts on transitions the platform may skip (paused straight to resumed).
class _PlayerLifecycleHookState extends ConsumerState<PlayerLifecycleHook>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!ref.read(playbackEngineProvider.exists)) return;
    final engine = ref.read(playbackEngineProvider).value;
    if (engine == null) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        unawaited(engine.onAppPaused());
      case AppLifecycleState.detached:
        unawaited(engine.onAppDetached());
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
