/// The phone's address on the Wi-Fi network, which the Cast file server binds
/// to and watches (add-playback task 7.10; design decision 16).
library;

/// Reports the phone's own IP address on the current Wi-Fi network.
///
/// The real implementation is platform glue in `app/` (Android
/// `ConnectivityManager` link properties, iOS `getifaddrs` on the Wi-Fi
/// interface); tests use `FakeLocalNetworkMonitor` from
/// `package:golpo_core/playback/testing.dart`.
abstract interface class LocalNetworkMonitor {
  /// The phone's IP address on Wi-Fi as text (`192.168.1.20`), or null when
  /// the phone is not on a Wi-Fi network.
  String? get wifiAddress;

  /// [wifiAddress] after each change (null when Wi-Fi is lost). A broadcast
  /// stream.
  Stream<String?> get wifiAddressChanges;
}
