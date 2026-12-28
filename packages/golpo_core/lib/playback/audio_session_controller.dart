/// Turns the platform audio session's interruptions into engine commands.
library;

import 'dart:async';

import 'audio_session.dart';
import 'playback_engine.dart';
import 'playback_settings_store.dart';
import 'playback_state.dart';

/// The single owner of interruption handling: the platform player's own
/// handling is off (just_audio `handleInterruptions: false`), so every pause,
/// resume and duck caused by the system goes through this controller to the
/// [engine], which saves the position, records the pause time (for smart
/// rewind) and republishes the media session as for any other command.
///
/// **Policy** (spec "Audio focus and interruptions", "Becoming noisy",
/// "Silent switch and mixing"):
///
/// | Event | Mixing off | Mixing on |
/// |---|---|---|
/// | [InterruptionBegan] `pause` (call, alarm, assistant) | pause if playing; remember to resume | same |
/// | [InterruptionBegan] `unknown` (another app took focus for good) | pause if playing; never resume | the book keeps playing and, if it plays, the session is activated again (see "Mixing") |
/// | [InterruptionBegan] `duck` (notification sound) | lower the volume ([PlaybackEngine.setDucked]) | same |
/// | [InterruptionEnded] `pause` (resuming allowed) | play, if this controller paused the book and the user did not play, pause or switch books since; smart rewind applies as after any pause | same |
/// | [InterruptionEnded] `unknown` (no resume) | forget the resume | same |
/// | [InterruptionEnded] `duck` | restore the volume | same |
/// | [BecomingNoisy] (headphones unplugged, Bluetooth gone) | pause if playing; never resume, also not on reconnect | same |
///
/// Every event other than a duck also restores the volume, so a duck whose
/// end never arrives (a full loss followed it) cannot leave the book quiet.
///
/// **Mixing**: the setting is read from the [settings] store by [start] and
/// changed with [setMixWithOthers], which saves it and reconfigures the
/// session at once.
///
/// **Taking the focus back while mixing** (PLY-605). On Android another
/// media app that starts (or restarts) its audio takes the focus for good;
/// the platform layer then gives up Golpo's request, so a book that keeps
/// playing would play with no audio focus at all. On the owner's Samsung
/// tablet (One UI 8, Android 16) Golpo's media card left the notification
/// shade at that moment and did not come back when the other audio paused;
/// on the stock emulator the card stayed, so the system UI's rule is not
/// known. Activating the session again (the mixing request: "may duck",
/// which never stops the other app) puts the playing book back in the state
/// it had when it started mixing, the state in which the card showed. Only
/// while the book plays: a paused book has nothing to keep.
///
/// **While a remote output plays** ([playsElsewhere], a Cast speaker) the
/// phone makes no sound, so nothing that happens to the phone's own audio
/// touches the book: a call, another app or headphones unplugged do not pause
/// the speaker, the end of a call does not start it, and a pause made before
/// the move is not undone after it. A volume lowered before the move is
/// restored.
///
/// Events are handled one at a time, in order.
final class AudioSessionController {
  /// Creates the controller; nothing happens before [start].
  AudioSessionController({
    required this.engine,
    required this.port,
    required this.settings,
    this.playsElsewhere,
  });

  /// The engine commanded.
  final PlaybackEngine engine;

  /// The platform session.
  final AudioSessionPort port;

  /// Where the mixing setting is kept.
  final PlaybackSettingsStore settings;

  /// Whether the book plays on a remote output now; null where there is none.
  final bool Function()? playsElsewhere;

  bool _mix = false;
  bool _ducked = false;
  bool _started = false;
  bool _disposed = false;

  /// The book this controller paused for a transient interruption and will
  /// resume when the system allows it; null when there is nothing to resume.
  String? _resumeBook;

  bool _lastPlaying = false;
  Future<void> _chain = Future.value();
  StreamSubscription<AudioSessionEvent>? _events;
  StreamSubscription<PlaybackState>? _states;

  /// Whether other apps' audio is mixed with the book (as last read or set).
  bool get mixWithOthers => _mix;

  /// Whether the volume is lowered for a short sound right now.
  bool get ducked => _ducked;

  /// Whether a transient interruption paused the book and will resume it.
  bool get resumePending => _resumeBook != null;

  /// Completes when every event received so far was handled.
  Future<void> get idle => _chain;

  /// Reads the mixing setting, configures the session and starts listening.
  /// Idempotent.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _lastPlaying = engine.state.isPlaying;
    _states = engine.states.listen(_onState);
    _events = port.events.listen(
      (e) => _chain = _chain.then((_) => _handle(e)),
    );
    try {
      _mix = await settings.mixWithOthers();
    } on Object {
      // Keep the default (no mixing).
    }
    if (_disposed) return;
    await _configure();
  }

  /// Changes the mixing setting, saves it and reconfigures the session.
  Future<void> setMixWithOthers({required bool on}) async {
    if (_disposed) return;
    _mix = on;
    try {
      await settings.setMixWithOthers(on: on);
    } on Object {
      // The value stays in effect for this session.
    }
    await _configure();
  }

  Future<void> _configure() async {
    try {
      await port.configure(AudioSessionSettings(mixWithOthers: _mix));
    } on Object {
      // Playback works with the previous configuration.
    }
  }

  /// Stops listening. The engine is left to its owner.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _events?.cancel();
    await _states?.cancel();
    await _chain;
  }

  /// A user play (a change to playing that this controller did not make) or
  /// another book cancels a pending resume.
  void _onState(PlaybackState state) {
    final playing = state.isPlaying;
    final book = _resumeBook;
    if (book != null && ((playing && !_lastPlaying) || state.bookId != book)) {
      _resumeBook = null;
    }
    _lastPlaying = playing;
  }

  Future<void> _handle(AudioSessionEvent event) async {
    if (_disposed) return;
    if (playsElsewhere?.call() ?? false) {
      _resumeBook = null;
      await _setDucked(false);
      return;
    }
    switch (event) {
      case InterruptionBegan(kind: InterruptionKind.duck):
        await _setDucked(true);
      case InterruptionBegan(kind: InterruptionKind.pause):
        await _setDucked(false);
        await _pauseFor(resume: true);
      case InterruptionBegan(kind: InterruptionKind.unknown):
        await _setDucked(false);
        if (!_mix) {
          await _pauseFor(resume: false);
        } else if (engine.state.isPlaying) {
          await _reactivate();
        }
      case InterruptionEnded(kind: InterruptionKind.duck):
        await _setDucked(false);
      case InterruptionEnded(:final shouldResume):
        await _setDucked(false);
        final book = _resumeBook;
        _resumeBook = null;
        final state = engine.state;
        if (shouldResume &&
            book != null &&
            state.bookId == book &&
            !state.isPlaying) {
          await engine.play();
        }
      case BecomingNoisy():
        await _setDucked(false);
        await _pauseFor(resume: false);
    }
  }

  Future<void> _pauseFor({required bool resume}) async {
    final state = engine.state;
    if (!state.isPlaying) {
      // Not ours to resume: the user had paused (or nothing plays). A second
      // interruption while one is pending keeps the pending resume only when
      // it is transient too.
      if (!resume) _resumeBook = null;
      return;
    }
    _resumeBook = resume ? state.bookId : null;
    // The state stream may still deliver ticks of the playing state; they are
    // not a change to playing, so they do not cancel the resume.
    _lastPlaying = true;
    await engine.pause();
  }

  /// Activates the session again for a book that keeps playing while
  /// mixing (see "Taking the focus back while mixing"); a refusal leaves the
  /// book playing as before.
  Future<void> _reactivate() async {
    try {
      await port.activate();
    } on Object {
      // Never fatal: the book plays on without the focus.
    }
  }

  Future<void> _setDucked(bool on) async {
    if (_ducked == on) return;
    _ducked = on;
    await engine.setDucked(ducked: on);
  }
}
