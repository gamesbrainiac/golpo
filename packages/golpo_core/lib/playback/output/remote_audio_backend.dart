/// The [AudioBackend] that plays on a Cast receiver (add-playback task 7.9;
/// design decision 15).
library;

import 'dart:async';

import '../audio_backend.dart';
import '../clock.dart';
import 'cast_media.dart';
import 'cast_session_limits.dart';
import 'remote_transport.dart';

/// Where a receiver fetches the files of the book from. `ServedMediaAddresses`
/// (the local file server, task 7.11) provides the real one; tests use
/// `FakeRemoteMediaAddresses`.
abstract interface class RemoteMediaAddresses {
  /// Whether the phone can offer files to a receiver now (it is on a network
  /// the receiver can reach).
  bool get onNetwork;

  /// [onNetwork] after each change: false when the phone leaves the network
  /// (every address handed out stops working), true when it is back (new
  /// addresses are needed). A broadcast stream.
  Stream<bool> get networkChanges;

  /// The format of each of [sources], in order: a lower-case file extension,
  /// or an empty string when it is not known. Never throws.
  Future<List<String>> formatsOf(List<BackendSource> sources);

  /// The address [receiver] can fetch the file at [index] of [sources] from.
  /// Asked for each time a file is opened. Throws when the file cannot be
  /// offered (a format the receiver cannot play, no Wi-Fi).
  Future<Uri> addressOf(
    RemoteDevice receiver,
    List<BackendSource> sources,
    int index,
  );

  /// The session ended: every address stops working. Never throws.
  Future<void> close();
}

/// Plays a list of files on one receiver, one item at a time: at the end of a
/// file it loads the next (a short gap is accepted, design decision 15).
///
/// **Position.** It comes from the receiver's reports and runs on between
/// them at the reported rate, for at most [CastSessionLimits.statusSilence].
///
/// **Which reports are believed.** A report about another item is dropped. A
/// report that arrives while a command is under way is dropped too. A report
/// that contradicts what Golpo expects (playing or not, the rate, the volume,
/// or a position further than [CastSessionLimits.positionTolerance] away) may
/// be a late one, sent before the last command, or a change made elsewhere;
/// it is never believed by itself. Golpo asks the receiver with
/// [RemoteTransport.requestStatus] and believes the answer.
///
/// **Speed.** [setSpeed] is a wish; [reportedRate] is what the receiver
/// really does, and the position follows that.
///
/// **Volume.** [setVolume] is the phone's own gain (boost, ducking, the sleep
/// timer's fade), a local-only effect: it is accepted and not applied here.
/// The speaker's volume is [receiverVolume].
///
/// **Connection.** While the connection is down ([connectionLost]) the
/// position holds at the last confirmed one and commands are remembered;
/// [connectionRestored] takes over the receiver's state and then applies what
/// the listener changed meanwhile.
final class RemoteAudioBackend
    implements UpdatableAudioBackend, ExternallyMovedBackend {
  /// Creates a backend that plays on [receiver] through [transport]. The
  /// session must be connected.
  RemoteAudioBackend({
    required this.transport,
    required this.receiver,
    required this.addresses,
    required this.clock,
  }) {
    _statusReports = transport.status.listen(_onStatus);
    _network = addresses.networkChanges.listen(_onNetwork);
  }

  /// The way to the receiver.
  final RemoteTransport transport;

  /// The receiver.
  final RemoteDevice receiver;

  /// Where the receiver fetches the files.
  final RemoteMediaAddresses addresses;

  /// Time and timers.
  final Clock clock;

  late final StreamSubscription<RemoteStatus> _statusReports;
  late final StreamSubscription<bool> _network;
  final _statuses = StreamController<BackendStatus>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _indexes = StreamController<int>.broadcast(sync: true);
  final _durations = StreamController<FileDuration>.broadcast(sync: true);
  final _errors = StreamController<BackendError>.broadcast(sync: true);
  final _moves = StreamController<void>.broadcast(sync: true);
  final _reports = StreamController<void>.broadcast(sync: true);
  final _takeovers = StreamController<void>.broadcast(sync: true);

  List<BackendSource> _sources = const [];
  int _index = 0;

  /// The address of the item on the receiver, or null while there is none.
  Uri? _url;

  /// The last confirmed position and when it was confirmed.
  Duration _anchor = Duration.zero;
  late DateTime _anchorAt = clock.now();
  Duration? _duration;
  BackendStatus _status = BackendStatus.idle;

  /// Whether the listener wants sound. Set when a command is made, so a file
  /// change under way does not start playing after a pause.
  bool _wantPlay = false;

  /// Play and pause calls that have not run yet: their wish outranks what the
  /// receiver reports.
  int _intents = 0;
  double _speed = 1;
  double _rate = 1;
  double _volume = 1;

  bool _offline = false;

  /// The phone is off the network the receiver fetches from: the receiver is
  /// paused, its address is dead and a new one is made when the phone is back
  /// (spec "Phone leaves Wi-Fi").
  bool _networkLost = false;

  /// Whether the book plays again when the phone is back on the network. A
  /// pause pressed meanwhile cancels it; a play pressed meanwhile asks for
  /// it.
  bool _resumeOnNetwork = false;

  /// What the listener changed while [_offline].
  bool _offlineIntent = false;
  bool _offlineSeek = false;
  bool _offlineSpeed = false;

  Future<void> _queue = Future.value();
  bool _busy = false;

  /// Bumped by every command that runs, so an answer asked for before it is
  /// not believed after it.
  int _changes = 0;
  int _loads = 0;

  /// Bumped whenever a file is opened.
  int _item = 0;
  bool _recheck = false;
  bool _asking = false;
  DateTime? _askedAt;
  final _waiting = <void Function()>{};
  Timer? _tick;
  bool _disposed = false;

  @override
  BackendStatus get status => _status;
  @override
  Stream<BackendStatus> get statuses => _statuses.stream;
  @override
  Stream<Duration> get positions => _positions.stream;
  @override
  int get currentIndex => _index;
  @override
  Stream<int> get currentIndexes => _indexes.stream;
  @override
  Stream<FileDuration> get durations => _durations.stream;
  @override
  Stream<BackendError> get errors => _errors.stream;
  @override
  Stream<void> get externalMoves => _moves.stream;

  /// No boost on a receiver.
  @override
  double get maxVolume => 1;

  /// Whether the phone is off the network the receiver fetches from, so the
  /// book is paused until it is back.
  bool get networkLost => _networkLost;

  /// The rate the receiver reports.
  double get reportedRate => _rate;

  /// The speaker's volume from 0 to 1, as last set or reported.
  double get receiverVolume => _volume;

  /// Emits when [reportedRate] or [receiverVolume] changed.
  Stream<void> get reports => _reports.stream;

  /// Emits when the receiver plays something that is not Golpo's.
  Stream<void> get takeovers => _takeovers.stream;

  /// The last position the receiver confirmed or a command set, without the
  /// time run on since. It is never past what was heard.
  Duration get confirmedPosition => _anchor;

  @override
  Duration get position {
    if (!_status.isSounding || _offline) return _anchor;
    var since = clock.now().difference(_anchorAt);
    if (since > CastSessionLimits.statusSilence) {
      since = CastSessionLimits.statusSilence;
    }
    return _clamp(
      _anchor + Duration(microseconds: (since.inMicroseconds * _rate).round()),
    );
  }

  Duration _clamp(Duration p) {
    final end = _duration;
    if (p.isNegative) return Duration.zero;
    return end != null && p > end ? end : p;
  }

  void _anchorTo(Duration p) {
    _anchor = _clamp(p);
    _anchorAt = clock.now();
  }

  void _checkLive() {
    if (_disposed) throw StateError('The backend is disposed.');
  }

  void _checkLoaded() {
    _checkLive();
    if (_sources.isEmpty) throw StateError('Nothing is loaded.');
  }

  void _setStatus(BackendStatus next) {
    if (_disposed) return;
    if (next != _status) {
      _status = next;
      _statuses.add(next);
    }
    if (_status.isSounding && !_offline) {
      _tick ??= clock.scheduleRepeating(
        CastSessionLimits.positionInterval,
        _onTick,
      );
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  void _onTick() {
    _positions.add(position);
    final now = clock.now();
    final asked = _askedAt;
    bool silent(DateTime since) =>
        now.difference(since) >= CastSessionLimits.statusSilence;
    if (silent(_anchorAt) && (asked == null || silent(asked))) {
      unawaited(_ask());
    }
  }

  // Commands.

  /// Runs [body] after the commands before it.
  Future<void> _command(Future<void> Function() body) {
    final result = _queue.then((_) async {
      if (_disposed) return;
      _busy = true;
      _changes++;
      try {
        await body();
      } finally {
        _busy = false;
        if (_recheck && !_disposed) {
          _recheck = false;
          unawaited(_ask());
        }
      }
    });
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _intent(Future<void> Function() body) async {
    _intents++;
    try {
      await _command(body);
    } finally {
      _intents--;
    }
  }

  /// Makes one call on the transport. It fails, never throws, when the
  /// receiver refuses, does not answer in time or the connection drops.
  Future<({bool ok, T? value})> _send<T>(Future<T> Function() call) async {
    if (_offline || _disposed) return (ok: false, value: null);
    final done = Completer<({bool ok, T? value})>();
    void fail() {
      if (!done.isCompleted) done.complete((ok: false, value: null));
    }

    final timer = clock.schedule(CastSessionLimits.commandTimeout, fail);
    _waiting.add(fail);
    unawaited(
      Future.sync(call).then((value) {
        if (!done.isCompleted) done.complete((ok: true, value: value));
      }, onError: (Object _) => fail()),
    );
    final reply = await done.future;
    timer.cancel();
    _waiting.remove(fail);
    return reply;
  }

  @override
  Future<void> load(
    List<BackendSource> sources, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    _checkLive();
    if (sources.isEmpty) throw ArgumentError.value(sources, 'sources');
    RangeError.checkValidIndex(index, sources, 'index');
    final list = List<BackendSource>.of(sources);
    final load = ++_loads;
    _wantPlay = false;
    await _command(() async {
      if (load != _loads) return;
      _sources = list;
      _setStatus(const BackendStatus(BackendPhase.loading));
      await _open(index, position);
      if (_disposed) return;
      _indexes.add(_index);
      _positions.add(this.position);
    });
  }

  /// Opens the file at [index] at [at] and plays it when sound is wanted.
  Future<void> _open(int index, Duration at) async {
    _item++;
    _index = index;
    _url = null;
    _duration = null;
    _anchorTo(at);
    if (_networkLost) {
      // Nothing can be fetched; the file opens when the phone is back.
      _resumeOnNetwork = _resumeOnNetwork || _wantPlay;
      _wantPlay = false;
      _setStatus(
        _resumeOnNetwork
            ? const BackendStatus(BackendPhase.buffering, playing: true)
            : const BackendStatus(BackendPhase.ready),
      );
      return;
    }
    if (_offline) {
      _setStatus(BackendStatus(BackendPhase.buffering, playing: _wantPlay));
      return;
    }
    final Uri url;
    final String format;
    try {
      format = (await addresses.formatsOf([_sources[index]])).single;
      url = await addresses.addressOf(receiver, _sources, index);
    } on Object catch (e) {
      return _fail('No address for the receiver: $e');
    }
    if (_disposed) return;
    final type = CastReceiverFormats.defaultMediaReceiver.contentTypes[format];
    final loaded = await _send(
      () => transport.load(url, _anchor, contentType: type),
    );
    if (_disposed) return;
    if (!loaded.ok) {
      if (_offline) {
        _setStatus(BackendStatus(BackendPhase.buffering, playing: _wantPlay));
        return;
      }
      return _fail('The receiver did not load the file.');
    }
    _url = url;
    _rate = 1;
    if (_speed != 1) await _send(() => transport.setRate(_speed));
    final answer = (await _send(transport.requestStatus)).value;
    if (_disposed) return;
    if (answer != null) {
      if (answer.item == RemoteItemState.failed) {
        return _fail('The receiver cannot play the file.');
      }
      _takeFacts(answer);
      // A receiver that opened the file somewhere else (the start) must not
      // take the book there: it is sent to the position once more.
      if (answer.item != RemoteItemState.finished &&
          (answer.position - _anchor).abs() >
              CastSessionLimits.positionTolerance) {
        await _send(() => transport.seek(_anchor));
      }
    }
    if (_disposed) return;
    _anchorTo(_anchor);
    if (_offline) {
      _setStatus(BackendStatus(BackendPhase.buffering, playing: _wantPlay));
      return;
    }
    if (_wantPlay) {
      await _start();
    } else {
      _setStatus(const BackendStatus(BackendPhase.ready));
    }
  }

  /// Takes what a report says about the item and the receiver, but not where
  /// it plays.
  void _takeFacts(RemoteStatus s) {
    final duration = s.duration;
    if (duration != null && duration > Duration.zero && duration != _duration) {
      _duration = duration;
      _durations.add(FileDuration(_index, duration));
    }
    if (s.rate != _rate || s.volume != _volume) {
      _rate = s.rate;
      _volume = s.volume;
      _reports.add(null);
    }
  }

  void _fail(String message) {
    if (_disposed) return;
    _wantPlay = false;
    _url = null;
    _setStatus(const BackendStatus(BackendPhase.failed));
    _errors.add(
      BackendError(
        BackendErrorKind.unknown,
        fileIndex: _index,
        message: message,
      ),
    );
  }

  /// Sends play and shows what came of it.
  Future<void> _start() async {
    final sent = await _send(transport.play);
    if (_disposed) return;
    if (sent.ok) {
      _anchorTo(_anchor);
      _setStatus(const BackendStatus(BackendPhase.ready, playing: true));
    } else if (_offline) {
      _offlineIntent = true;
      _setStatus(const BackendStatus(BackendPhase.buffering, playing: true));
    } else {
      _setStatus(const BackendStatus(BackendPhase.ready));
      await _askInCommand();
    }
  }

  @override
  Future<void> play() async {
    _checkLoaded();
    if (_networkLost) {
      // It plays when the phone is back; until then the receiver stays
      // silent and the book shows the wish, like while it is out of reach.
      _resumeOnNetwork = true;
      _wantPlay = true;
      _setStatus(const BackendStatus(BackendPhase.buffering, playing: true));
      return;
    }
    _wantPlay = true;
    await _intent(() async {
      final phase = _status.phase;
      if (_sources.isEmpty ||
          phase == BackendPhase.completed ||
          phase == BackendPhase.failed) {
        _wantPlay = false;
        return;
      }
      if (!_wantPlay || _status.playing) return;
      if (_offline) {
        _offlineIntent = true;
        _setStatus(BackendStatus(phase, playing: true));
        return;
      }
      await _start();
    });
  }

  @override
  Future<void> pause() {
    _checkLive();
    _resumeOnNetwork = false;
    return _pause();
  }

  Future<void> _pause() async {
    _wantPlay = false;
    await _intent(() async {
      if (_wantPlay || _sources.isEmpty || !_status.playing) return;
      if (_offline) {
        _offlineIntent = true;
        _setStatus(BackendStatus(_status.phase));
        return;
      }
      final sent = await _send(transport.pause);
      if (_disposed) return;
      if (sent.ok) {
        _anchorTo(position);
        _setStatus(const BackendStatus(BackendPhase.ready));
      } else if (_offline) {
        _offlineIntent = true;
        _setStatus(const BackendStatus(BackendPhase.buffering));
      } else {
        // The receiver may still play: show what it says, not the wish.
        await _askInCommand();
      }
    });
  }

  @override
  Future<void> seek(int index, Duration position) async {
    _checkLoaded();
    RangeError.checkValidIndex(index, _sources, 'index');
    await _command(() async {
      if (index >= _sources.length) return;
      final was = _index;
      final phase = _status.phase;
      if (phase == BackendPhase.completed || phase == BackendPhase.failed) {
        _wantPlay = false;
      }
      if (index != _index || _url == null) {
        await _reopen(index, position);
      } else if (_offline) {
        _offlineSeek = true;
        _anchorTo(position);
      } else {
        final target = _clamp(position);
        final sent = await _send(() => transport.seek(target));
        if (_disposed) return;
        if (sent.ok) {
          _anchorTo(target);
        } else if (_offline) {
          _offlineSeek = true;
          _anchorTo(target);
        } else {
          // The item may be gone from the receiver (it had just ended).
          await _reopen(index, target);
        }
      }
      if (_disposed) return;
      if (_index != was) _indexes.add(_index);
      _positions.add(this.position);
    });
  }

  Future<void> _reopen(int index, Duration at) {
    _setStatus(BackendStatus(BackendPhase.buffering, playing: _wantPlay));
    return _open(index, at);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _checkLive();
    if (speed <= 0) throw ArgumentError.value(speed, 'speed');
    _speed = speed;
    await _command(() async {
      if (_url == null) return;
      if (_offline) {
        _offlineSpeed = true;
        return;
      }
      await _sendSpeed();
    });
  }

  Future<void> _sendSpeed() async {
    await _send(() => transport.setRate(_speed));
    final answer = (await _send(transport.requestStatus)).value;
    if (_disposed) return;
    if (_offline) {
      _offlineSpeed = true;
      return;
    }
    // Time played so far counts at the old rate.
    if (_status.isSounding) _anchorTo(position);
    if (answer != null) _takeFacts(answer);
  }

  @override
  Future<void> setVolume(double volume) async {
    _checkLive();
    if (volume < 0 || volume > maxVolume) {
      throw ArgumentError.value(volume, 'volume');
    }
  }

  /// Sets the speaker's volume, clamped to 0 to 1. Without a connection
  /// nothing changes.
  Future<void> setReceiverVolume(double volume) async {
    _checkLive();
    if (_offline) return;
    final before = _volume;
    final next = volume.clamp(0.0, 1.0);
    // Taken at once, so quick presses of a volume button add up.
    _volume = next;
    _reports.add(null);
    await _command(() async {
      final sent = await _send(() => transport.setVolume(next));
      if (sent.ok || _disposed || _volume != next) return;
      _volume = before;
      _reports.add(null);
    });
  }

  @override
  Future<void> updateSources(List<BackendSource> sources) async {
    _checkLoaded();
    if (sources.length < _sources.length) {
      throw ArgumentError.value(sources, 'sources', 'shorter than the list');
    }
    final list = List<BackendSource>.of(sources);
    await _command(() async {
      if (_sources.isEmpty || list.length < _sources.length) return;
      _sources = list;
    });
  }

  @override
  Future<void> stop() async {
    _checkLive();
    _wantPlay = false;
    _loads++;
    await _command(() async {
      if (_status.playing) await _send(transport.pause);
      if (_disposed) return;
      _item++;
      _sources = const [];
      _index = 0;
      _url = null;
      _duration = null;
      _anchorTo(Duration.zero);
      _setStatus(BackendStatus.idle);
    });
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _tick?.cancel();
    for (final fail in _waiting.toList()) {
      fail();
    }
    await _statusReports.cancel();
    await _network.cancel();
    await _statuses.close();
    await _positions.close();
    await _indexes.close();
    await _durations.close();
    await _errors.close();
    await _moves.close();
    await _reports.close();
    await _takeovers.close();
  }

  // Reports.

  void _onStatus(RemoteStatus s) {
    if (_disposed || _offline || _url == null) return;
    if (_busy) {
      _recheck = true;
      return;
    }
    if (s.url != null && s.url != _url) {
      // Late news of the previous file, or another app's item: the answer
      // tells.
      unawaited(_ask());
      return;
    }
    if (_agrees(s)) {
      _accept(s);
    } else {
      unawaited(_ask());
    }
  }

  bool _agrees(RemoteStatus s) {
    if (s.item == RemoteItemState.finished) {
      final end = _duration;
      return _status.playing &&
          end != null &&
          end - position <= CastSessionLimits.positionTolerance;
    }
    return s.item != RemoteItemState.failed &&
        s.playing == _status.playing &&
        (s.rate - _rate).abs() <= CastSessionLimits.rateTolerance &&
        (s.volume - _volume).abs() <= CastSessionLimits.volumeTolerance &&
        !_isMove(s);
  }

  bool _isMove(RemoteStatus s) =>
      (s.position - position).abs() > CastSessionLimits.positionTolerance;

  /// Asks the receiver what is true and believes the answer, unless a command
  /// ran meanwhile (then it asks again after it).
  Future<void> _ask() async {
    if (_asking || _disposed || _offline || _url == null) return;
    _asking = true;
    _askedAt = clock.now();
    final changes = _changes;
    final answer = (await _send(transport.requestStatus)).value;
    _asking = false;
    if (answer == null || _disposed || _offline || _url == null) return;
    if (_busy) {
      _recheck = true;
    } else if (changes != _changes) {
      unawaited(_ask());
    } else {
      _believe(answer);
    }
  }

  Future<void> _askInCommand() async {
    final answer = (await _send(transport.requestStatus)).value;
    if (answer != null && !_disposed && _url != null) _believe(answer);
  }

  void _believe(RemoteStatus s) {
    if (s.url != null && s.url != _url) {
      _takeovers.add(null);
    } else {
      _accept(s);
    }
  }

  void _accept(RemoteStatus s) {
    switch (s.item) {
      case RemoteItemState.finished:
        _takeFacts(s);
        _onFinished();
        return;
      case RemoteItemState.failed:
        _anchorTo(position);
        _fail('The receiver stopped playing the file.');
        return;
      case RemoteItemState.loaded:
      case RemoteItemState.buffering:
    }
    final moved = _isMove(s);
    _takeFacts(s);
    _anchorTo(s.position);
    if (_intents == 0) _wantPlay = s.playing;
    // Announced before the status, so the listener's position follows a move
    // back in the same step.
    if (moved) _moves.add(null);
    _setStatus(
      BackendStatus(
        s.item == RemoteItemState.buffering && s.playing
            ? BackendPhase.buffering
            : BackendPhase.ready,
        playing: s.playing,
      ),
    );
    _positions.add(position);
  }

  /// The file played to its end: the next one, or the end of the list.
  void _onFinished() {
    _anchorTo(_duration ?? position);
    if (_index >= _sources.length - 1) {
      _wantPlay = false;
      _url = null;
      _setStatus(const BackendStatus(BackendPhase.completed));
      return;
    }
    _setStatus(BackendStatus(BackendPhase.buffering, playing: _wantPlay));
    final item = _item;
    _url = null;
    unawaited(
      _command(() async {
        // A seek or a load made meanwhile wins.
        if (item != _item || _index >= _sources.length - 1) return;
        await _open(_index + 1, Duration.zero);
        if (_disposed) return;
        _indexes.add(_index);
        _positions.add(position);
      }),
    );
  }

  // Network.

  void _onNetwork(bool onNetwork) {
    if (_disposed) return;
    if (!onNetwork) {
      if (_networkLost) return;
      _networkLost = true;
      _resumeOnNetwork = _wantPlay;
      // The address is dead: later reports are about nothing we can use, and
      // the file is opened again when the phone is back.
      _url = null;
      // The receiver is paused now, not when it has run out of what it
      // buffered. This is no pause of the listener's, so it can be undone.
      unawaited(_pause());
      _reports.add(null);
      return;
    }
    if (!_networkLost) return;
    _networkLost = false;
    final resume = _resumeOnNetwork;
    _resumeOnNetwork = false;
    _reports.add(null);
    unawaited(
      _command(() async {
        final phase = _status.phase;
        if (_sources.isEmpty ||
            phase == BackendPhase.completed ||
            phase == BackendPhase.failed) {
          return;
        }
        _wantPlay = resume;
        // While the receiver cannot be reached too, `connectionRestored`
        // opens the file (there is no address).
        await _open(_index, _anchor);
      }),
    );
  }

  // Connection.

  /// The receiver cannot be reached. Commands under way end, the position
  /// goes back to the last confirmed one and holds.
  void connectionLost() {
    if (_offline || _disposed) return;
    _offline = true;
    for (final fail in _waiting.toList()) {
      fail();
    }
    final phase = _status.phase;
    if (phase == BackendPhase.ready || phase == BackendPhase.buffering) {
      _setStatus(
        BackendStatus(BackendPhase.buffering, playing: _status.playing),
      );
    }
  }

  /// The same session is back: takes over what the receiver does now, then
  /// applies what the listener asked for meanwhile.
  Future<void> connectionRestored() async {
    if (!_offline || _disposed) return;
    _offline = false;
    await _command(() async {
      final want = _wantPlay;
      final intent = _offlineIntent;
      final seek = _offlineSeek;
      final speed = _offlineSpeed;
      _offlineIntent = _offlineSeek = _offlineSpeed = false;
      if (_sources.isEmpty) return;
      final phase = _status.phase;
      if (phase == BackendPhase.completed || phase == BackendPhase.failed) {
        return;
      }
      if (_url == null) return _open(_index, _anchor);
      final answer = (await _send(transport.requestStatus)).value;
      if (_disposed) return;
      if (_offline) {
        // Dropped again: keep what is still to be done.
        _offlineIntent |= intent;
        _offlineSeek |= seek;
        _offlineSpeed |= speed;
        return;
      }
      if (answer != null && answer.url != null && answer.url != _url) {
        _takeovers.add(null);
        return;
      }
      final gone =
          answer == null ||
          answer.item == RemoteItemState.failed ||
          (answer.item == RemoteItemState.finished && (seek || !want));
      if (gone) {
        // The receiver gave up without the phone: open the file again where
        // the listener was.
        return _open(_index, _anchor);
      }
      if (seek) {
        _takeFacts(answer);
        final sent = await _send(() => transport.seek(_anchor));
        if (_disposed) return;
        if (!sent.ok) {
          _offlineSeek = _offline;
          if (!_offline) return _open(_index, _anchor);
          return;
        }
        _anchorTo(_anchor);
        _setStatus(BackendStatus(BackendPhase.ready, playing: answer.playing));
      } else {
        _accept(answer);
      }
      if (speed) await _sendSpeed();
      if (!intent || _disposed || want == _status.playing) return;
      _wantPlay = want;
      if (want) return _start();
      final sent = await _send(transport.pause);
      if (_disposed) return;
      if (sent.ok) {
        _anchorTo(position);
        _setStatus(const BackendStatus(BackendPhase.ready));
      } else if (_offline) {
        _offlineIntent = true;
      }
    });
  }
}
