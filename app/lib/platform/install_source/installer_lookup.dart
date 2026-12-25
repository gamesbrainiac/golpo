import 'package:flutter/services.dart';

/// Which package installed this Android app (add-open-distribution task 1.8).
/// Open edition only: the About section of a store build never builds or asks
/// one, and the store flavour's native code answers nothing.
abstract interface class InstallerLookup {
  /// The installer's package name, or null when the platform does not say.
  /// Never throws.
  Future<String?> installerPackage();
}

/// [InstallerLookup] over `me.nafiulis.golpo/install_source`, method
/// `installer`, answering a package name or null. A channel error, a missing
/// handler or a non-text answer is null: nothing is guessed.
final class ChannelInstallerLookup implements InstallerLookup {
  /// Creates the lookup; [channel] is a test seam. There is no timeout: the
  /// native handler answers at once, and a timer would outlive widget tests.
  ChannelInstallerLookup({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  /// The platform channel's name.
  static const channelName = 'me.nafiulis.golpo/install_source';

  final MethodChannel _channel;

  @override
  Future<String?> installerPackage() async {
    try {
      final value = await _channel.invokeMethod<Object?>('installer');
      return value is String ? value : null;
    } on Object {
      return null;
    }
  }
}
