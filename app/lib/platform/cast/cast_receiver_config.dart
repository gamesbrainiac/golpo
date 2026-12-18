/// Which Cast receiver application Golpo casts to (add-playback design
/// decision 14).
library;

/// The receiver application id. The Default Media Receiver needs no hosted
/// page and no Cast developer registration; a custom CAF receiver would
/// replace [appId] here, nowhere else on the Dart side. The Android side reads
/// the id the Dart side sends with `startDiscovery`.
abstract final class CastReceiverConfig {
  /// The Default Media Receiver's application id.
  static const defaultMediaReceiverAppId = 'CC1AD845';

  /// The application id discovery filters on and sessions launch.
  static const appId = defaultMediaReceiverAppId;
}
