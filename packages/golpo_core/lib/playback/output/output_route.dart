/// The current audio output as the player and the media controls show it
/// (add-playback task 2.6; spec "Output route display").
library;

/// What kind of output the audio goes to.
enum OutputKind {
  /// The phone's own speaker (or earpiece).
  phoneSpeaker,

  /// Wired headphones or a wired headset (also USB audio).
  wiredHeadphones,

  /// A Bluetooth speaker, headphones or hearing aid.
  bluetooth,

  /// A car's audio system.
  car,

  /// An AirPlay receiver.
  airPlay,

  /// A Cast receiver (set by the output coordinator of group 7; a platform
  /// device list never reports it).
  cast,

  /// An output the platform reports but this app has no kind for.
  unknown,
}

/// The short names of the output kinds, as the player and the media
/// notification say them.
extension OutputKindName on OutputKind {
  /// "Phone", "Headphones", "Bluetooth", "Car", "AirPlay", "Cast" or
  /// "Speaker" (an output of no known kind).
  String get displayName => switch (this) {
    OutputKind.phoneSpeaker => 'Phone',
    OutputKind.wiredHeadphones => 'Headphones',
    OutputKind.bluetooth => 'Bluetooth',
    OutputKind.car => 'Car',
    OutputKind.airPlay => 'AirPlay',
    OutputKind.cast => 'Cast',
    OutputKind.unknown => 'Speaker',
  };
}

/// One audio output: its [kind], the [name] of the device when it is known
/// and whether any output is [available] at all.
final class OutputRoute {
  /// Creates a route.
  const OutputRoute({required this.kind, this.name, this.available = true});

  /// The phone speaker, which is what plays when nothing else is connected
  /// and what the player shows before the platform has answered.
  static const OutputRoute phoneSpeaker = OutputRoute(
    kind: OutputKind.phoneSpeaker,
  );

  /// The platform reports no output at all.
  static const OutputRoute none = OutputRoute(
    kind: OutputKind.unknown,
    available: false,
  );

  /// The kind of the output.
  final OutputKind kind;

  /// The device's name ("Buds"), or null when the platform gives none. Never
  /// an empty string.
  final String? name;

  /// False when there is no output to play on.
  final bool available;

  /// Whether the iOS lock-screen card should offer chapter commands: spec
  /// "iOS lock screen and Control Centre controls" enables them only while a
  /// Bluetooth or wired output is current (a car is one of those two), so
  /// that the card keeps its skip buttons on the phone speaker.
  bool get enablesChapterCommands =>
      available &&
      (kind == OutputKind.bluetooth ||
          kind == OutputKind.wiredHeadphones ||
          kind == OutputKind.car);

  @override
  bool operator ==(Object other) =>
      other is OutputRoute &&
      other.kind == kind &&
      other.name == name &&
      other.available == available;

  @override
  int get hashCode => Object.hash(kind, name, available);

  @override
  String toString() => 'OutputRoute($kind, $name, available: $available)';
}

/// Which of several connected outputs is the one audio plays on: Cast, then
/// AirPlay, car, Bluetooth, wired, the phone speaker, and last unknown ones.
/// The first of equal kinds wins. No candidates give [OutputRoute.none].
OutputRoute chooseOutputRoute(Iterable<OutputRoute> candidates) {
  OutputRoute? best;
  for (final candidate in candidates) {
    if (!candidate.available) continue;
    if (best == null || _rank(candidate.kind) < _rank(best.kind)) {
      best = candidate;
    }
  }
  return best ?? OutputRoute.none;
}

int _rank(OutputKind kind) => switch (kind) {
  OutputKind.cast => 0,
  OutputKind.airPlay => 1,
  OutputKind.car => 2,
  OutputKind.bluetooth => 3,
  OutputKind.wiredHeadphones => 4,
  OutputKind.phoneSpeaker => 5,
  OutputKind.unknown => 6,
};

/// The platform's view of the current output.
abstract interface class OutputRouteSource {
  /// The route now. Never throws: a platform failure gives the phone
  /// speaker, which is what plays when nothing else is known.
  Future<OutputRoute> current();

  /// The route after each change. A broadcast stream; it emits only when the
  /// route differs from the one before.
  Stream<OutputRoute> get changes;
}
