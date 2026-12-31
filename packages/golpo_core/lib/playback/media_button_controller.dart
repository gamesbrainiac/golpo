/// The policy for headset and Bluetooth media buttons.
library;

import 'dart:async';

import 'clock.dart';
import 'media_session.dart';
import 'media_session_controller.dart';
import 'playback_state.dart';

/// A raw media button event from the platform.
enum MediaButtonEvent {
  /// The single headset hook (Android "media" button, iOS play/pause
  /// toggle): one press toggles, a double press is next.
  hook,

  /// An explicit play key.
  play,

  /// An explicit pause key.
  pause,

  /// The next track key: next chapter.
  next,

  /// The previous track key: previous chapter.
  previous,
}

/// Maps media button events to commands (spec "Headset and Bluetooth
/// buttons").
///
/// | Event | Effect |
/// |---|---|
/// | [MediaButtonEvent.hook], one press | toggle: pause while playing or buffering, else play (retry in an error that offers it) |
/// | [MediaButtonEvent.hook], one press while a summary is read aloud | silence: the reading stops and the book stays paused |
/// | [MediaButtonEvent.hook], two presses | next chapter |
/// | [MediaButtonEvent.hook], three or more presses | previous chapter |
/// | [MediaButtonEvent.play] / [MediaButtonEvent.pause] | play / pause |
/// | [MediaButtonEvent.next] / [MediaButtonEvent.previous] | next / previous chapter (ignored without chapters) |
///
/// **Press counting.** Only the hook is counted. The first press starts a
/// [pressWindow]; every further press restarts it; when it ends without a
/// press the count decides. The third press decides at once. So a single
/// press acts [pressWindow] after the press (a deliberate delay: acting at
/// once would pause and then have to undo it for a double press); explicit
/// keys never wait.
///
/// **While a summary is read aloud** ([MediaSessionController.silenceVoice]) the
/// book is paused, but the listener hears a voice. Android delivers the pause
/// key of a headset or a car as the hook, so a press then means pause.
///
/// **No book loaded** (nothing loaded in the engine): any hook gesture and
/// the play key start the most recently listened book through
/// [openLastPlayed]; with no such book, or no [openLastPlayed], nothing
/// happens. Pause, next and previous do nothing.
final class MediaButtonController {
  /// Creates the controller.
  MediaButtonController({
    required this.controller,
    required this.clock,
    this.openLastPlayed,
    this.pressWindow = const Duration(milliseconds: 400),
  });

  /// Runs the commands.
  final MediaSessionController controller;

  /// Times the press window.
  final Clock clock;

  /// Loads and plays the most recently listened book; does nothing when
  /// there is none. Null where the app cannot start one.
  Future<void> Function()? openLastPlayed;

  /// How long after a hook press another press still counts with it.
  final Duration pressWindow;

  Timer? _timer;
  int _presses = 0;
  Completer<void>? _gesture;

  /// Handles [event]. For a hook press the future completes when the
  /// gesture was decided and its command finished; never throws.
  Future<void> press(MediaButtonEvent event) {
    switch (event) {
      case MediaButtonEvent.hook:
        return _hook();
      case MediaButtonEvent.play:
        return _noBook ? _openLast() : _run(MediaSessionCommand.play);
      case MediaButtonEvent.pause:
        return _noBook ? Future.value() : _run(MediaSessionCommand.pause);
      case MediaButtonEvent.next:
        return _noBook ? Future.value() : _run(MediaSessionCommand.nextChapter);
      case MediaButtonEvent.previous:
        return _noBook
            ? Future.value()
            : _run(MediaSessionCommand.previousChapter);
    }
  }

  /// Drops a gesture in progress without acting; its future completes.
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _presses = 0;
    _finish();
  }

  bool get _noBook {
    final s = controller.engine.state;
    return s.status == PlaybackStatus.idle && s.book == null;
  }

  Future<void> _hook() {
    final gesture = _gesture ??= Completer<void>();
    _presses++;
    _timer?.cancel();
    if (_presses >= 3) {
      _timer = null;
      unawaited(_decide());
    } else {
      _timer = clock.schedule(pressWindow, () => unawaited(_decide()));
    }
    return gesture.future;
  }

  Future<void> _decide() async {
    final presses = _presses;
    _presses = 0;
    _timer = null;
    try {
      if (_noBook) {
        await _openLast();
      } else if (presses == 1) {
        await _run(
          controller.engine.state.isPlaying ||
                  (controller.silenceVoice?.call() ?? false)
              ? MediaSessionCommand.pause
              : MediaSessionCommand.play,
        );
      } else if (presses == 2) {
        await _run(MediaSessionCommand.nextChapter);
      } else {
        await _run(MediaSessionCommand.previousChapter);
      }
    } finally {
      _finish();
    }
  }

  void _finish() {
    final gesture = _gesture;
    _gesture = null;
    if (gesture != null && !gesture.isCompleted) gesture.complete();
  }

  Future<void> _openLast() async {
    try {
      await openLastPlayed?.call();
    } on Object {
      // Best effort: errors of the book itself end up in the engine's state.
    }
  }

  Future<void> _run(MediaSessionCommand command) async {
    try {
      await controller.handle(command);
    } on Object {
      // handle never throws; a bug there must not break the button queue.
    }
  }
}
