/// Every limit of the Cast session in one place (add-playback task 7.9), so
/// none is written inline in the session or the remote backend.
library;

/// Limits of a Cast session.
abstract final class CastSessionLimits {
  /// How long a receiver may take to accept a session (spec "Connection
  /// failed").
  static const connectTimeout = Duration(seconds: 15);

  /// How long Golpo waits for a dropped session to come back before the book
  /// returns to the phone, paused (spec "Reconnect fails").
  static const reconnectTimeout = Duration(seconds: 30);

  /// How long one command may take before it counts as refused.
  static const commandTimeout = Duration(seconds: 10);

  /// How far a reported position may be from the expected one and still be
  /// believed at once. A larger difference is a late report or a seek made
  /// elsewhere, and Golpo asks the receiver which.
  static const positionTolerance = Duration(seconds: 3);

  /// How long the position runs on without a report from the receiver. Then
  /// it holds, so that a dead connection cannot carry the saved position past
  /// what was heard, and Golpo asks for a status.
  static const statusSilence = Duration(seconds: 5);

  /// How often the position is published while the receiver plays.
  static const positionInterval = Duration(milliseconds: 200);

  /// How far a reported rate may be from the expected one and still count as
  /// the same.
  static const rateTolerance = 0.01;

  /// The same for the volume (receivers round it to their own steps).
  static const volumeTolerance = 0.03;

  /// How much one press of a volume button changes the receiver's volume.
  static const volumeStep = 0.05;
}
