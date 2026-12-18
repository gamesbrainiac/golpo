/// Every limit of the Cast local file server in one place (add-playback task
/// 7.10), so none is written inline in the server.
library;

/// Limits of the local file server for Cast.
abstract final class CastServingLimits {
  /// Random bytes in a session token: 128 bits (design decision 16), sent as
  /// 32 lower-case hex digits.
  static const tokenBytes = 16;

  /// How long a session token is valid after the session starts. When it
  /// passes the server stops as if the session had ended, so a URL that
  /// leaked cannot be used for ever. Twelve hours outlasts any one sitting;
  /// a longer listen needs a new session (and token) from the Cast session.
  static const tokenLifetime = Duration(hours: 12);

  /// A connection with no request for this long is closed, so idle or
  /// half-open connections from the LAN do not pile up.
  static const idleTimeout = Duration(seconds: 30);

  /// The most bytes of header names and values a request may carry; larger
  /// requests get 431. Receivers send well under 2 KiB.
  static const maxHeaderBytes = 8192;

  /// The longest `Range` header value accepted; longer values get 416.
  static const maxRangeHeaderLength = 64;

  /// The most digits in one range position (keeps `int.parse` from
  /// overflowing; 15 digits is far beyond any file).
  static const maxRangeDigits = 15;

  /// The most files one session may serve; the index in the URL has at most
  /// four digits.
  static const maxFiles = 9999;
}
