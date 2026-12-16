import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The system media volume, the one the hardware volume buttons change (the
/// "Play on" picker's volume control follows it: the volume of the current
/// output is the system media volume while that output is the current one).
abstract interface class SystemVolumePort {
  /// The volume from 0 to 1, or null when this platform cannot say. Never
  /// throws.
  Future<double?> current();

  /// Sets the volume to [volume] from 0 to 1. Never throws.
  Future<void> setVolume(double volume);
}

/// [SystemVolumePort] over a platform channel (`me.nafiulis.golpo/system_volume`,
/// methods `get` and `set`). Android answers it with `AudioManager`'s music
/// stream; a platform without the channel (iOS until it gets one, the host)
/// answers null, and the picker then says to use the volume buttons.
final class ChannelSystemVolumePort implements SystemVolumePort {
  /// Creates the port; [channel] is the test seam.
  ChannelSystemVolumePort([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName);

  /// The platform channel's name.
  static const channelName = 'me.nafiulis.golpo/system_volume';

  final MethodChannel _channel;

  @override
  Future<double?> current() async {
    try {
      final value = await _channel.invokeMethod<double>('get');
      return value?.clamp(0.0, 1.0);
    } on Object catch (error) {
      debugPrint('System volume not read: $error');
      return null;
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    try {
      await _channel.invokeMethod<void>('set', {
        'volume': volume.clamp(0.0, 1.0),
      });
    } on Object catch (error) {
      debugPrint('System volume not set: $error');
    }
  }
}
