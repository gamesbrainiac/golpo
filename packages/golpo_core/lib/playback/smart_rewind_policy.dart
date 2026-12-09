/// Smart rewind: how far to step back when resuming after a pause.
library;

/// One row of the step table: pauses shorter than [under] (and not shorter
/// than the previous row's) rewind by [rewind].
final class SmartRewindStep {
  /// Creates a step.
  const SmartRewindStep({required this.under, required this.rewind});

  /// Exclusive upper bound of the pause length this step covers.
  final Duration under;

  /// How far to rewind for such a pause.
  final Duration rewind;

  @override
  bool operator ==(Object other) =>
      other is SmartRewindStep &&
      other.under == under &&
      other.rewind == rewind;

  @override
  int get hashCode => Object.hash(under, rewind);

  @override
  String toString() => 'SmartRewindStep(<$under: $rewind)';
}

/// Maps the length of a pause to the rewind applied on resume.
///
/// The table is ordered: a pause of length `d` takes the first step whose
/// `under` is greater than `d` (so a pause exactly at a threshold falls into
/// the next step), else [beyond]. Thresholds must be positive and strictly
/// ascending and amounts non-negative; the constructor throws [ArgumentError]
/// otherwise. Immutable and pure.
final class SmartRewindPolicy {
  /// Creates a validated policy.
  SmartRewindPolicy({
    required List<SmartRewindStep> steps,
    required this.beyond,
    this.enabled = true,
  }) : steps = List.unmodifiable(steps) {
    var previous = Duration.zero;
    for (final step in steps) {
      if (step.under <= previous) {
        throw ArgumentError.value(
          steps,
          'steps',
          'thresholds must be positive and strictly ascending',
        );
      }
      if (step.rewind.isNegative) {
        throw ArgumentError.value(
          steps,
          'steps',
          'amounts must not be negative',
        );
      }
      previous = step.under;
    }
    if (beyond.isNegative) {
      throw ArgumentError.value(beyond, 'beyond', 'must not be negative');
    }
  }

  /// The default table: 0 s under 10 s, 5 s under 1 minute, 10 s under 10
  /// minutes, 15 s under 1 hour and 30 s beyond.
  factory SmartRewindPolicy.standard() => SmartRewindPolicy(
    steps: const [
      SmartRewindStep(under: Duration(seconds: 10), rewind: Duration.zero),
      SmartRewindStep(
        under: Duration(minutes: 1),
        rewind: Duration(seconds: 5),
      ),
      SmartRewindStep(
        under: Duration(minutes: 10),
        rewind: Duration(seconds: 10),
      ),
      SmartRewindStep(under: Duration(hours: 1), rewind: Duration(seconds: 15)),
    ],
    beyond: const Duration(seconds: 30),
  );

  /// Reads the text written by [encode].
  ///
  /// Throws [FormatException] when [text] is not valid (including a table
  /// the constructor would reject).
  factory SmartRewindPolicy.decode(String text) {
    try {
      final parts = text.split(';');
      if (parts.length != 3) throw const FormatException('Expected 3 parts');
      final steps = <SmartRewindStep>[];
      if (parts[1].isNotEmpty) {
        for (final row in parts[1].split(',')) {
          final pair = row.split(':');
          steps.add(
            SmartRewindStep(
              under: Duration(milliseconds: int.parse(pair[0])),
              rewind: Duration(milliseconds: int.parse(pair[1])),
            ),
          );
        }
      }
      return SmartRewindPolicy(
        enabled: switch (parts[0]) {
          '1' => true,
          '0' => false,
          _ => throw const FormatException('Bad enabled flag'),
        },
        steps: steps,
        beyond: Duration(milliseconds: int.parse(parts[2])),
      );
    } on ArgumentError catch (e) {
      throw FormatException(e.toString(), text);
    }
  }

  /// Whether smart rewind is on. When off, [rewindFor] is always zero.
  final bool enabled;

  /// The ordered step table.
  final List<SmartRewindStep> steps;

  /// The rewind for pauses at or past the last step's threshold.
  final Duration beyond;

  /// How far to rewind after a pause of [paused] (a negative pause counts as
  /// zero).
  Duration rewindFor(Duration paused) {
    if (!enabled) return Duration.zero;
    for (final step in steps) {
      if (paused < step.under) return step.rewind;
    }
    return beyond;
  }

  /// A copy with [enabled] replaced.
  SmartRewindPolicy withEnabled(bool value) =>
      SmartRewindPolicy(enabled: value, steps: steps, beyond: beyond);

  /// Text form for settings storage, for example
  /// `1;10000:0,60000:5000;30000` (enabled; threshold:amount rows in
  /// milliseconds; the amount beyond).
  String encode() {
    final rows = steps
        .map((s) => '${s.under.inMilliseconds}:${s.rewind.inMilliseconds}')
        .join(',');
    return '${enabled ? 1 : 0};$rows;${beyond.inMilliseconds}';
  }

  @override
  bool operator ==(Object other) =>
      other is SmartRewindPolicy && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;

  @override
  String toString() => 'SmartRewindPolicy(${encode()})';
}
