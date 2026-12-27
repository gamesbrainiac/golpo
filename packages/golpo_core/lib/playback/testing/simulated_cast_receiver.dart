/// A simulated Cast receiver (add-playback task 7.9): the speaker's side of a
/// session. No Cast hardware is available, so this is what the Cast session is
/// tested against.
library;

import 'dart:async';

import '../clock.dart';
import '../output/remote_transport.dart';

/// Plays one item at a time against a [Clock], like the Default Media
/// Receiver: loading starts paused at rate 1, the rate is clamped to
/// [minRate] and [maxRate], the volume is its own, and at the end of an item
/// it goes idle. It reports to [onStatus] on every change and once a second
/// while it plays.
final class SimulatedCastReceiver {
  /// Creates a receiver on [clock]. [durations] gives the length of an item by
  /// the end of its address; any other lasts [defaultDuration].
  SimulatedCastReceiver(
    this.clock, {
    Map<String, Duration> durations = const {},
    this.defaultDuration = const Duration(minutes: 10),
    this.minRate = 0.5,
    this.maxRate = 2,
  }) : durations = Map.of(durations);

  /// The clock that drives the simulation.
  final Clock clock;

  /// The length of an item by the end of its address (the file location).
  /// Mutable.
  final Map<String, Duration> durations;

  /// The length of an item not in [durations].
  final Duration defaultDuration;

  /// The slowest rate it plays at.
  final double minRate;

  /// The fastest rate it plays at.
  final double maxRate;

  /// Where reports go; the client sets it.
  void Function(RemoteStatus status)? onStatus;

  /// Stops the reports when false.
  bool reporting = true;

  /// Whether a load ignores the position and opens at the start.
  bool ignoresStartPosition = false;

  Uri? _url;
  Duration _length = Duration.zero;
  Duration _position = Duration.zero;
  DateTime? _since;
  double _rate = 1;
  double _volume = 0.5;
  RemoteItemState _item = RemoteItemState.loaded;
  Timer? _tick;
  Timer? _end;

  /// The address of the loaded item, or null.
  Uri? get url => _url;

  /// Whether sound comes out of the speaker.
  bool get isPlaying => _since != null;

  /// The volume of the speaker.
  double get volume => _volume;

  /// The rate it plays at.
  double get rate => _rate;

  /// The position in the item.
  Duration get position {
    final since = _since;
    if (since == null) return _position;
    final at =
        _position +
        Duration(
          microseconds: (clock.now().difference(since).inMicroseconds * _rate)
              .round(),
        );
    return at > _length ? _length : at;
  }

  /// The status now, or null when nothing was loaded.
  RemoteStatus? get status {
    final url = _url;
    if (url == null) return null;
    final idle =
        _item == RemoteItemState.finished || _item == RemoteItemState.failed;
    return RemoteStatus(
      // An idle receiver reports position 0.
      position: idle ? Duration.zero : position,
      playing: isPlaying,
      rate: _rate,
      volume: _volume,
      item: _item,
      url: url,
      duration: _length,
    );
  }

  void _report() {
    final now = status;
    if (reporting && now != null) onStatus?.call(now);
  }

  void _halt() {
    _position = position;
    _since = null;
    _tick?.cancel();
    _end?.cancel();
    _tick = _end = null;
  }

  void _run() {
    _halt();
    _since = clock.now();
    _tick = clock.scheduleRepeating(const Duration(seconds: 1), _report);
    _end = clock.schedule(
      Duration(
        microseconds: ((_length - _position).inMicroseconds / _rate).ceil(),
      ),
      () {
        _halt();
        _item = RemoteItemState.finished;
        _report();
      },
    );
  }

  void _checkItem() {
    if (_url == null || _item != RemoteItemState.loaded) {
      throw StateError('no item');
    }
  }

  /// Loads [url] at [position], paused.
  void load(Uri url, Duration position) {
    _halt();
    _url = url;
    _rate = 1;
    _item = RemoteItemState.loaded;
    _length = defaultDuration;
    for (final MapEntry(:key, :value) in durations.entries) {
      if (url.path.endsWith(key)) _length = value;
    }
    _position = ignoresStartPosition ? Duration.zero : position;
    _report();
  }

  /// Plays (also what somebody does on the speaker itself).
  void play() {
    _checkItem();
    if (!isPlaying) _run();
    _report();
  }

  /// Pauses (also what somebody does on the speaker itself).
  void pause() {
    _checkItem();
    _halt();
    _report();
  }

  /// Seeks (also what somebody does on the speaker itself).
  void seek(Duration position) {
    _checkItem();
    final playing = isPlaying;
    _halt();
    _position = position > _length ? _length : position;
    if (playing) _run();
    _report();
  }

  /// Sets the rate, clamped to what the receiver supports.
  void setRate(double rate) {
    _checkItem();
    final playing = isPlaying;
    _halt();
    _rate = rate.clamp(minRate, maxRate);
    if (playing) _run();
    _report();
  }

  /// Sets the speaker's volume.
  void setVolume(double volume) {
    _volume = volume;
    _report();
  }

  /// Gives the item up, as when it cannot fetch the file.
  void fail() {
    _halt();
    _item = RemoteItemState.failed;
    _report();
  }

  /// Stops and unloads.
  void stop() {
    _halt();
    _url = null;
  }
}
