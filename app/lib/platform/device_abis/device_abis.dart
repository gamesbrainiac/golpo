import 'package:flutter/services.dart';

/// The processor interfaces (ABIs) this Android device supports, most
/// preferred first (add-open-distribution task 2.9). Open edition only: the
/// store flavour's native code answers nothing, and no store code asks.
abstract interface class DeviceAbis {
  /// The supported ABI names, most preferred first (`arm64-v8a`, ...); empty
  /// when the platform does not say. Never throws.
  Future<List<String>> supportedAbis();
}

/// [DeviceAbis] over `me.nafiulis.golpo/install_source`, method `abis`,
/// answering a list of names (`Build.SUPPORTED_ABIS`). A channel error, a
/// missing handler or a malformed answer is the empty list: nothing is
/// guessed, and the caller then takes the universal APK.
final class ChannelDeviceAbis implements DeviceAbis {
  /// Creates the lookup; [channel] is a test seam.
  ChannelDeviceAbis({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  /// The platform channel's name (shared with the installer lookup).
  static const channelName = 'me.nafiulis.golpo/install_source';

  final MethodChannel _channel;

  @override
  Future<List<String>> supportedAbis() async {
    try {
      final value = await _channel.invokeMethod<Object?>('abis');
      if (value is! List) return const [];
      return [
        for (final item in value)
          if (item is String) item,
      ];
    } on Object {
      return const [];
    }
  }
}
