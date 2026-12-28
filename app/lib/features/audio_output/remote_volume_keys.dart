import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/player/player_providers.dart';

/// Sends the phone's volume buttons to the speaker while a Cast session plays
/// (spec "Remote volume and reconnection"). Then the phone's own volume does
/// not change; without a session the buttons are left to the system.
///
/// Only while the app shows: in the background Android gives an app no volume
/// keys (design, "Risks").
class RemoteVolumeKeys extends ConsumerStatefulWidget {
  /// Creates the hook around [child].
  const RemoteVolumeKeys({required this.child, super.key});

  /// The app.
  final Widget child;

  @override
  ConsumerState<RemoteVolumeKeys> createState() => _RemoteVolumeKeysState();
}

class _RemoteVolumeKeysState extends ConsumerState<RemoteVolumeKeys> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    final up = event.logicalKey == LogicalKeyboardKey.audioVolumeUp;
    if (!up && event.logicalKey != LogicalKeyboardKey.audioVolumeDown) {
      return false;
    }
    // Without an engine there is no session, and none is made for a key.
    if (!ref.read(playbackEngineProvider.exists)) return false;
    final session = ref.read(remotePlaybackSessionProvider);
    if (session == null) return false;
    // The release belongs to the press.
    if (event is KeyUpEvent) return session.state.isRemote;
    return session.handleVolumeButton(up: up);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
