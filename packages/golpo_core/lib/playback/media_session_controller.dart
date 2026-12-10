/// The bridge between the playback engine and the platform media session.
library;

import 'dart:async';

import 'clock.dart';
import 'media_session.dart';
import 'playback_engine.dart';
import 'playback_state.dart';

/// What happened when the app's task was removed (Android: swiped from
/// recents).
enum TaskRemovedOutcome {
  /// Playing: playback goes on and the notification stays (the foreground
  /// service keeps the process alive).
  keptPlaying,

  /// Not playing: the position was saved and the session stopped, which
  /// removes the notification and lets the service end.
  stopped,
}

/// Publishes the engine's state to a [MediaSessionPort] and runs the
/// platform's commands on the engine. Platform-neutral; the app's
/// audio_service handler forwards to it.
///
/// **Publishing** (throttled): the item is published whenever it changes
/// (book, title, author, chapter, artwork, scrubber length) and never twice
/// when equal. The state is published when anything but the position
/// changes (status, play flag, speed, controls and their labels, error), and
/// on a position jump: when the engine's position differs from the
/// platform's extrapolation of the last published state (position + elapsed
/// wall time x speed) by more than [positionTolerance]. Position ticks while
/// playing normally therefore publish nothing.
///
/// **Commands**: play (retry in an error that offers it), pause, seek
/// (scrubber position, relative to the chapter when the item is chapter
/// scoped), rewind and fast forward (the engine's skip intervals, read when
/// pressed), previous and next chapter (ignored when the book has fewer than
/// two chapters), stop. Add bookmark is reserved and ignored.
///
/// **Lifecycle**: on Android the foreground service follows
/// [MediaSessionState.playing]; [stop] publishes the idle state (the
/// notification goes away) until the engine plays again; [onTaskRemoved]
/// keeps a playing book playing and stops a paused one. Positions are saved
/// through the engine's lifecycle hooks on both paths.
final class MediaSessionController {
  /// Creates the controller; nothing is published before [start].
  ///
  /// [coverExists] tells whether a cover file is still on disk (else the
  /// [defaultArtwork] is used); paths that are URIs with a scheme other than
  /// `file` are passed on unchecked.
  MediaSessionController({
    required this.engine,
    required this.port,
    required this.clock,
    required this._options,
    this.defaultArtwork,
    this._coverExists = _always,
    this.positionTolerance = const Duration(seconds: 1),
  });

  static bool _always(String path) => true;

  /// The engine driven by the controls.
  final PlaybackEngine engine;

  /// Where the session goes.
  final MediaSessionPort port;

  /// Wall time for the published update times.
  final Clock clock;

  /// The artwork for books without a cover (a bundled Golpo image).
  final Uri? defaultArtwork;

  /// How far the engine's position may drift from the platform's
  /// extrapolation before the state is published again.
  final Duration positionTolerance;

  final bool Function(String path) _coverExists;
  MediaSessionOptions _options;
  StreamSubscription<PlaybackState>? _subscription;
  StreamSubscription<void>? _settings;
  MediaSessionItem? _item;
  MediaSessionState? _state;
  bool _stopped = false;

  /// The options in effect.
  MediaSessionOptions get options => _options;

  /// The last published item, or null.
  MediaSessionItem? get item => _item;

  /// The last published state, or null.
  MediaSessionState? get state => _state;

  /// Content offered for browsing (Android Auto, car head units): none in
  /// this change, so a car treats Golpo as an ordinary Bluetooth audio
  /// source that shows the single published item and its controls.
  List<MediaSessionItem> get browsableItems => const [];

  /// Starts following the engine and publishes its current state.
  void start() {
    _subscription ??= engine.states.listen(_onEngine);
    _settings ??= engine.settingsChanges.listen((_) => refresh());
    _onEngine(engine.state);
  }

  /// Stops following the engine. Publishes nothing more.
  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _settings?.cancel();
    _settings = null;
  }

  /// Changes the options (for example iOS chapter commands when the route
  /// changes, or bookmarks) and republishes.
  void updateOptions(MediaSessionOptions options) {
    _options = options;
    refresh();
  }

  /// Re-evaluates the engine state now, for changes that the engine does
  /// not emit; it runs by itself when the engine reports a settings change.
  void refresh() => _onEngine(engine.state);

  void _onEngine(PlaybackState s) {
    if (_stopped) {
      if (!s.isPlaying) return;
      _stopped = false;
      _item = null;
      _state = null;
    }
    // No book (never loaded, or unloaded): the next book's item is
    // published again, even when it is the same book.
    if (s.status == PlaybackStatus.idle) _item = null;
    final now = clock.now();
    final item = mediaSessionItem(s, artwork: _artworkFor(s));
    if (item != null && item != _item) {
      _item = item;
      port.publishItem(item);
    }
    final next = mediaSessionState(
      s,
      options: _options,
      skipBack: engine.skipBackInterval,
      skipForward: engine.skipForwardInterval,
      now: now,
    );
    final last = _state;
    if (last != null && last.sameShapeAs(next)) {
      final drift = next.position - last.positionAt(now);
      if (drift.abs() <= positionTolerance) return;
    }
    _publishState(next);
  }

  void _publishState(MediaSessionState next) {
    _state = next;
    port.publishState(next);
  }

  Uri? _artworkFor(PlaybackState s) {
    final cover = s.book?.coverLocation;
    if (cover != null && cover.isNotEmpty) {
      final uri = _coverUri(cover);
      if (uri.scheme != 'file' || _coverExists(uri.toFilePath())) return uri;
    }
    return defaultArtwork;
  }

  static Uri _coverUri(String location) {
    final parsed = Uri.tryParse(location);
    // A scheme of one letter is a Windows drive, not a URI scheme.
    if (parsed != null && parsed.scheme.length > 1) return parsed;
    return Uri.file(location);
  }

  /// Runs a platform command on the engine. [position] is the scrubber
  /// position for [MediaSessionCommand.seek]. Completes when the engine
  /// command completed; never throws.
  Future<void> handle(MediaSessionCommand command, {Duration? position}) {
    final s = engine.state;
    switch (command) {
      case MediaSessionCommand.play:
        if (s.status == PlaybackStatus.error && (s.error?.canRetry ?? false)) {
          return engine.retry();
        }
        return engine.play();
      case MediaSessionCommand.pause:
        return engine.pause();
      case MediaSessionCommand.seek:
        if (position == null) return Future.value();
        return engine.seek(_bookPosition(s, position));
      case MediaSessionCommand.rewind:
        return engine.skipBack();
      case MediaSessionCommand.fastForward:
        return engine.skipForward();
      case MediaSessionCommand.previousChapter:
        if (!hasChapterNavigation(s)) return Future.value();
        return engine.previousChapter();
      case MediaSessionCommand.nextChapter:
        if (!hasChapterNavigation(s)) return Future.value();
        return engine.nextChapter();
      case MediaSessionCommand.stop:
        return stop();
      case MediaSessionCommand.addBookmark:
        // Reserved for the bookmarks task; not published before.
        return Future.value();
    }
  }

  /// The book position of a scrubber [position].
  static Duration _bookPosition(PlaybackState s, Duration position) {
    final start = hasChapterNavigation(s) ? s.chapterStart : Duration.zero;
    final target = start + (position.isNegative ? Duration.zero : position);
    return target > s.total && s.total > Duration.zero ? s.total : target;
  }

  /// Stops the session: pauses (saving the position) and publishes the idle
  /// state, which removes the notification and ends the Android service.
  /// The book stays loaded; the session comes back when the engine plays
  /// again.
  Future<void> stop() async {
    if (engine.state.isPlaying) {
      await engine.pause();
    } else {
      await engine.onAppPaused();
    }
    _stopped = true;
    _item = null;
    _publishState(MediaSessionState.idle(clock.now()));
  }

  /// The app's task was removed (swiped from recents). Playing: the position
  /// is saved and playback continues with the notification. Otherwise the
  /// position is saved and the session [stop]s.
  Future<TaskRemovedOutcome> onTaskRemoved() async {
    if (engine.state.isPlaying) {
      await engine.onAppPaused();
      return TaskRemovedOutcome.keptPlaying;
    }
    await engine.onAppDetached();
    await stop();
    return TaskRemovedOutcome.stopped;
  }
}
