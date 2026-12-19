/// The auto-activate window of the sleep timer.
library;

/// Minutes in a day.
const int minutesPerDay = 24 * 60;

/// The default length of an auto-started timer.
const Duration defaultAutoSleepDuration = Duration(minutes: 30);

/// A daily time window in which starting playback also starts a sleep timer
/// of [duration]. Times are minutes of the local day (0 to 1439), compared as
/// plain clock readings, so a DST change never shifts the window.
///
/// The window includes [startMinute] and excludes [endMinute]. When the end
/// is before the start it spans midnight (22:00 to 06:00). Judgement call:
/// start equal to end is an empty window ("never"), not the whole day.
final class SleepTimerWindow {
  /// Creates a window.
  const SleepTimerWindow({
    this.enabled = false,
    this.startMinute = 22 * 60,
    this.endMinute = 6 * 60,
    this.duration = defaultAutoSleepDuration,
  }) : assert(startMinute >= 0 && startMinute < minutesPerDay),
       assert(endMinute >= 0 && endMinute < minutesPerDay);

  /// Whether auto-activation is on.
  final bool enabled;

  /// Minute of the local day the window opens (inclusive).
  final int startMinute;

  /// Minute of the local day the window closes (exclusive).
  final int endMinute;

  /// The length of the timer an auto-start begins.
  final Duration duration;

  /// Whether [localNow] (read as a wall-clock time; its zone is ignored) is
  /// inside the window. False when disabled.
  bool contains(DateTime localNow) {
    if (!enabled || startMinute == endMinute) return false;
    final m = localNow.hour * 60 + localNow.minute;
    if (startMinute < endMinute) return m >= startMinute && m < endMinute;
    return m >= startMinute || m < endMinute;
  }

  /// A copy with the given values replaced.
  SleepTimerWindow copyWith({
    bool? enabled,
    int? startMinute,
    int? endMinute,
    Duration? duration,
  }) => SleepTimerWindow(
    enabled: enabled ?? this.enabled,
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
    duration: duration ?? this.duration,
  );

  /// The stored form: `enabled,start,end,durationMinutes`.
  String encode() =>
      '${enabled ? 1 : 0},$startMinute,$endMinute,${duration.inMinutes}';

  /// Reads [encode]'s output; anything malformed gives the default window.
  static SleepTimerWindow decode(String? text) {
    final parts = text?.split(',');
    if (parts == null || parts.length != 4) return const SleepTimerWindow();
    final n = [for (final p in parts) int.tryParse(p)];
    if (n.contains(null)) return const SleepTimerWindow();
    final start = n[1]!;
    final end = n[2]!;
    final minutes = n[3]!;
    if (start < 0 || start >= minutesPerDay) return const SleepTimerWindow();
    if (end < 0 || end >= minutesPerDay) return const SleepTimerWindow();
    if (minutes < 1 || minutes > 720) return const SleepTimerWindow();
    return SleepTimerWindow(
      enabled: n[0] == 1,
      startMinute: start,
      endMinute: end,
      duration: Duration(minutes: minutes),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SleepTimerWindow &&
      other.enabled == enabled &&
      other.startMinute == startMinute &&
      other.endMinute == endMinute &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(enabled, startMinute, endMinute, duration);

  @override
  String toString() => 'SleepTimerWindow(${encode()})';
}
