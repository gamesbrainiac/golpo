/// Playback speed as an exact decimal value.
library;

/// A playback speed from 0.5 to 4.0 in steps of 0.05.
///
/// The value is held as whole hundredths (`135` is 1.35×), so stepping never
/// drifts: [up] and [down] are integer arithmetic and [value] is the integer
/// divided by 100, which is the double nearest to the decimal and so equals
/// the literal (`PlaybackSpeed.of(1.35).value == 1.35`).
final class PlaybackSpeed implements Comparable<PlaybackSpeed> {
  const PlaybackSpeed._(this.hundredths);

  /// The speed with [hundredths], snapped to 0.05 and clamped to
  /// [min]..[max].
  factory PlaybackSpeed.fromHundredths(int hundredths) {
    final snapped = (hundredths / stepHundredths).round() * stepHundredths;
    return PlaybackSpeed._(
      snapped.clamp(min.hundredths, max.hundredths).toInt(),
    );
  }

  /// The speed nearest to [value]: rounded to the nearest 0.05 (halfway
  /// rounds up) and clamped to [min]..[max]. A value that is not finite
  /// (NaN, infinity) gives [normal].
  factory PlaybackSpeed.of(double value) {
    if (!value.isFinite) return normal;
    // Clamp before scaling so huge values cannot overflow the integer.
    final bounded = value.clamp(0.0, 10.0);
    return PlaybackSpeed.fromHundredths((bounded * 100).round());
  }

  /// The slowest speed, 0.5×.
  static const min = PlaybackSpeed._(50);

  /// The fastest speed, 4.0×.
  static const max = PlaybackSpeed._(400);

  /// Normal speed, 1.0×.
  static const normal = PlaybackSpeed._(100);

  /// One step, in hundredths.
  static const stepHundredths = 5;

  /// Speed in hundredths of normal speed: 50 to 400, a multiple of 5.
  final int hundredths;

  /// The speed as a double (exactly the decimal, for example 1.35).
  double get value => hundredths / 100;

  /// One step faster; stays at [max].
  PlaybackSpeed get up => PlaybackSpeed.fromHundredths(hundredths + 5);

  /// One step slower; stays at [min].
  PlaybackSpeed get down => PlaybackSpeed.fromHundredths(hundredths - 5);

  /// Display text as the spec writes speeds: at least one decimal, no
  /// trailing zero beyond it, then the multiplication sign U+00D7 (×):
  /// `0.5×`, `1.0×`, `1.35×`, `4.0×`.
  String get label {
    final whole = hundredths ~/ 100;
    final frac = (hundredths % 100).toString().padLeft(2, '0');
    final trimmed = frac.endsWith('0') ? frac.substring(0, 1) : frac;
    return '$whole.$trimmed\u00d7';
  }

  @override
  int compareTo(PlaybackSpeed other) => hundredths.compareTo(other.hundredths);

  @override
  bool operator ==(Object other) =>
      other is PlaybackSpeed && other.hundredths == hundredths;

  @override
  int get hashCode => hundredths.hashCode;

  @override
  String toString() => label;
}
