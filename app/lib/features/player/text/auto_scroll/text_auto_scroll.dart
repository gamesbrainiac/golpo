import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo_core/golpo_core.dart';

// The Text tab's auto-scroll and estimated place (add-companion-texts task
// 3.21, design "Scroll policy", D9 and D16; locate-by-listening task 6.8:
// nothing is drawn beside the text).
//
// One [TextAutoScroll] per open reader. It owns the 1 Hz sampling of the
// playback position; asks the pure [AutoScrollPolicy] (core, task 3.20)
// whether to scroll; carries the one command out through the reader's block
// addressed API ([ReaderPlacer.placeAt]); keeps the reader told of the
// estimated place (the paragraph a screen reader labels) (whether following or free, while it is in view); and makes
// the callbacks the policy documents (`scrollFinished`, `scrollInterrupted`,
// `followJumpLanded`, `refollowed`).
//
// When it samples. Only while the Text tab is shown and the app is in the
// foreground, and only while something can change: playback is playing, the
// position moved since the last sample, or the policy still waits for its
// 2 second interval or for a scroll to end. A paused player with a still
// position stops the timer; the next position change starts it again, and so
// does a new estimate the policy could not act on at once. There
// is no timer at all while the cover shows or the app is in the background.
//
// Which chapter. The estimate is built for the audio chapter the FOLLOW
// controller has (its debounced `audioChapterChanged`), and sampled only
// while playback is in that same chapter. Between the audio entering a new
// chapter and the follow controller issuing its jump nothing is sampled, so
// one chapter change never scrolls twice. The same holds from the moment the
// reader sends the audio somewhere ("Listen from ...") until it is there: a
// sample in between would scroll the text to the place the audio is leaving.

/// Samples the policy at this period.
const Duration autoScrollSamplePeriod = Duration(
  milliseconds: 1000 ~/ kAutoScrollSampleRate,
);

/// How far from the place it was sent to the audio may be and count as arrived
/// (it plays on, and its position is reported a few times a second).
const int _arrivedWithinMs = 3000;

/// How far the audio may be from where playing on would have brought it before
/// it counts as moved by a seek. Its position is reported a few times a second.
const int _seekFromMs = 1500;

/// How many samples [TextAutoScroll.whenArrived] waits for the text to arrive.
const int _arrivalLimit = 8;

/// See the library comment.
class TextAutoScroll {
  TextAutoScroll({
    required this.bookId,
    required this._follow,
    required this._reader,
    required this._watcher,
    required this._now,
    required this._reducedMotion,
    this._onSeek,
  }) : _policy = AutoScrollPolicy(now: _now) {
    _states = _follow.states.listen(_followChanged);
  }

  final String bookId;
  final TextFollowController _follow;
  final ReaderPlacer _reader;
  final EstimateWatcher _watcher;
  final Duration Function() _now;
  final bool Function() _reducedMotion;

  /// The audio moved otherwise than by playing on: a seek or another chapter.
  final void Function()? _onSeek;
  final AutoScrollPolicy _policy;
  late final StreamSubscription<TextFollowState> _states;

  Timer? _timer;
  bool _shown = false;
  bool _resumed = true;
  bool _disposed = false;
  AutoScrollPlayback? _playback;
  int? _previousTickMs;

  /// When [_playback] came.
  Duration _playbackAt = Duration.zero;

  WordIndex? _index;
  ChapterEstimate? _estimate;
  Object? _estimateKey;
  StreamSubscription<ChapterEstimate>? _estimateSub;
  int? _inFlight;
  bool _sampleQueued = false;
  bool _inFollowEvent = false;

  /// The place was just corrected and its new estimate is not here yet.
  bool _correctionDue = false;

  /// Told when the text has come to rest at the estimated place.
  bool Function()? _onArrival;
  int _arrivalTicks = 0;

  /// Where the reader sent the audio, until it is there (null: nowhere).
  ({int audioChapter, int ms})? _sentTo;
  bool _sendEnded = false;

  /// How many times the policy was sampled (for tests).
  @visibleForTesting
  int samples = 0;

  /// Whether the sampling timer is running (for tests).
  @visibleForTesting
  bool get timerRunning => _timer != null;

  // ------------------------------------------------------------------ inputs

  /// The text's word index arrived (null: this text has no estimate).
  void indexReady(WordIndex? index) {
    if (_disposed || identical(index, _index)) return;
    _index = index;
    _refreshEstimate();
  }

  /// Playback moved or changed (null: another book, or nothing loaded).
  void playbackChanged(AutoScrollPlayback? next) {
    if (_disposed) return;
    final before = _playback;
    final now = _now();
    final since = now - _playbackAt;
    _playback = next;
    _playbackAt = now;
    if (next == null) return;
    final seek = before == null || _isSeek(before, next, since);
    final moved =
        before == null ||
        before.positionMs != next.positionMs ||
        before.playing != next.playing ||
        before.audioChapter != next.audioChapter;
    if (before == null ||
        before.audioChapter != next.audioChapter ||
        before.durationMs != next.durationMs ||
        before.origin != next.origin) {
      _refreshEstimate();
    }
    if (moved) _ensureTimer();
    if (seek) {
      _syncMarker();
      if (before != null) _onSeek?.call();
    }
    if (_sentTo != null && (_sendEnded || _arrived)) {
      _sentTo = null;
      _sample();
    }
  }

  static bool _isSeek(
    AutoScrollPlayback before,
    AutoScrollPlayback next,
    Duration since,
  ) {
    if (before.audioChapter != next.audioChapter) return true;
    final played = before.advancing ? since.inMilliseconds * before.speed : 0;
    final from = before.positionMs;
    // Reports may come late, so anything between standing still and playing
    // on is no seek.
    return next.positionMs < from - _seekFromMs ||
        next.positionMs > from + played + _seekFromMs;
  }

  bool get _arrived {
    final to = _sentTo;
    final playback = _playback;
    return to != null &&
        playback != null &&
        playback.audioChapter == to.audioChapter &&
        (playback.positionMs - to.ms).abs() <= _arrivedWithinMs;
  }

  /// Following was turned on and the audio is being sent to [ms] of
  /// [audioChapter] ("Listen from this chapter", "Listen from about here").
  /// Call it BEFORE the follow controller hears of it: nothing is sampled
  /// until the audio is there, then the next sample lands at the estimate.
  /// Always report the end with [audioSent].
  void sendingAudio(int audioChapter, int ms) {
    if (_disposed) return;
    refollowed();
    _sentTo = (audioChapter: audioChapter, ms: ms);
    _sendEnded = false;
    if (_arrived) _sentTo = null;
  }

  /// The seek of [sendingAudio] ended. With [failed] the audio stayed where
  /// it was and sampling goes on at once; otherwise it goes on with the next
  /// position at the latest.
  void audioSent({required bool failed}) {
    if (_disposed || _sentTo == null) return;
    _sendEnded = true;
    if (!failed) return;
    _sentTo = null;
    _sample();
  }

  /// Whether the Text tab is showing.
  set shown(bool value) {
    if (_disposed || value == _shown) return;
    _shown = value;
    _shownOrResumed(value);
  }

  void _shownOrResumed(bool value) {
    if (value) {
      _previousTickMs = null;
      _ensureTimer();
      _sample();
    } else {
      _stopTimer();
    }
  }

  /// Whether the app is in the foreground.
  set resumed(bool value) {
    if (_disposed || value == _resumed) return;
    _resumed = value;
    _shownOrResumed(value);
  }

  /// The reader's own scroll was started by the user: the scroll in flight
  /// (if any) is over and nothing is re-issued. The caller also reports it to
  /// the follow controller (`readerScrolled(byUser: true)`), which sets free.
  void userScrolled() {
    _sentTo = null;
    final id = _inFlight;
    if (id == null) return;
    _inFlight = null;
    _policy.scrollInterrupted(id);
  }

  /// Following was turned on again (the indicator, Cover and back to Text):
  /// the next sample lands at the estimate.
  void refollowed() {
    if (_disposed) return;
    _sentTo = null;
    _policy.refollowed();
    _ensureTimer();
  }

  /// The place was corrected in the store and following is on: lands at the
  /// new estimate, once. Nothing is sampled with the old one; without a new
  /// one (the place was right already) the next tick lands.
  void landAfterCorrection() {
    if (_disposed) return;
    refollowed();
    _correctionDue = true;
  }

  /// A follow jump settled (call right after `TextFollowController.jumpSettled`).
  /// [atEstimate] is false for the jump that restores the saved place, which
  /// must not be scrolled away from. [landedAtEstimate] says the jump itself
  /// went to the estimated place; when it went to the chapter start only (no
  /// estimate known yet) the next sample still lands at the estimate.
  void followJumpLanded({
    bool atEstimate = true,
    bool landedAtEstimate = true,
  }) {
    if (_disposed) return;
    _policy.followJumpLanded(atEstimate: atEstimate);
    if (atEstimate && !landedAtEstimate) _policy.refollowed();
    _ensureTimer();
  }

  /// Samples now (the "Go to the estimated position" action: lands at the
  /// estimate whatever the interval).
  void landNow() {
    if (_disposed) return;
    _sentTo = null;
    _policy.refollowed();
    _ensureTimer();
    _sample();
  }

  /// [landNow], unless the estimated place already is in the comfortable zone
  /// (the ear while the text follows: nothing has to move then).
  void landUnlessInZone() {
    if (_disposed) return;
    final audio = _follow.state.audioChapter;
    final at = audio == null ? null : estimatedPositionFor(audio);
    if (at != null && _reader.isReady) {
      final place = _reader
          .viewportFacts(at.chapter, at.block, at.blockFraction)
          .markerFraction;
      if (place != null &&
          place >= kAutoScrollZoneTop &&
          place <= kAutoScrollZoneBottom) {
        return;
      }
    }
    landNow();
  }

  /// Calls [arrived] as soon as the text has come to rest at the estimated
  /// place, and again at each later moment that is so while it answers false,
  /// for [_arrivalLimit] at most. It replaces an earlier one. Call it after
  /// what turns following on and makes the text move.
  void whenArrived(bool Function() arrived) {
    if (_disposed) return;
    _onArrival = arrived;
    _arrivalTicks = 0;
    _ensureTimer();
  }

  /// [whenArrived] is no longer wanted.
  void forgetArrival() => _onArrival = null;

  /// The reader has laid out a landing: the text may have arrived.
  void readerSettled() {
    if (_onArrival != null) _sample();
  }

  void _arrivedNow() {
    if (_correctionDue || !_follow.state.following) return;
    if (_onArrival?.call() ?? false) _onArrival = null;
  }

  /// The estimated place of audio chapter [audioChapter] now, or null when
  /// there is none (no index yet, no estimate, another chapter playing).
  EstimatedPosition? estimatedPositionFor(int audioChapter) {
    final playback = _playback;
    final estimate = _estimate;
    if (playback == null ||
        estimate == null ||
        playback.audioChapter != audioChapter ||
        _follow.state.audioChapter != audioChapter) {
      return null;
    }
    return estimate.at(playback.positionMs);
  }

  /// Whether the estimate of audio chapter [audioChapter] is known now (it
  /// may still say there is no place, as for a very short chapter).
  bool estimateKnownFor(int audioChapter) =>
      _estimate != null &&
      _playback?.audioChapter == audioChapter &&
      _follow.state.audioChapter == audioChapter;

  /// The estimate of audio chapter [audioChapter] as it is now, or null when
  /// it is not known (see [estimateKnownFor]). For the paragraph actions.
  ChapterEstimate? estimateFor(int audioChapter) =>
      estimateKnownFor(audioChapter) ? _estimate : null;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _onArrival = null;
    _stopTimer();
    unawaited(_states.cancel());
    unawaited(_estimateSub?.cancel());
    _estimateSub = null;
  }

  // ---------------------------------------------------------------- estimate

  /// The follow state changed. The policy sees the change at once (a jump
  /// issued while following is seen "in flight" before it settles), so that a
  /// return to following is counted by the jump's landing and not landed on a
  /// second time by the next sample. The sample waits for the end of the
  /// current event: the follow controller changes its state in several
  /// steps, and the caller reports a landing (`followJumpLanded`) right after
  /// the step that ends a jump.
  void _followChanged(TextFollowState state) {
    _inFollowEvent = true;
    _refreshEstimate();
    _inFollowEvent = false;
    if (_sampleQueued) return;
    _sampleQueued = true;
    scheduleMicrotask(() {
      _sampleQueued = false;
      _sample();
    });
  }

  void _refreshEstimate() {
    if (_disposed) return;
    final state = _follow.state;
    final playback = _playback;
    final index = _index;
    final audio = state.audioChapter;
    final target = state.targetTextChapter;
    if (index == null ||
        audio == null ||
        playback == null ||
        playback.audioChapter != audio ||
        (target == null && playback.origin != AudioChapterOrigin.wholeBook)) {
      _watch(null, audio ?? 0, null, null, null);
      return;
    }
    _watch(
      (
        audio,
        target,
        playback.durationMs,
        playback.origin,
        identityHashCode(index),
      ),
      audio,
      index,
      playback,
      target,
    );
  }

  /// Watches the estimate for [key], or none when [key] is null.
  void _watch(
    Object? key,
    int audio,
    WordIndex? index,
    AutoScrollPlayback? playback,
    int? target,
  ) {
    if (key == _estimateKey) return;
    _estimateKey = key;
    unawaited(_estimateSub?.cancel());
    _estimateSub = null;
    _estimate = null;
    if (_inFollowEvent) {
      // The follow controller is still telling its listeners about the last
      // change (a match was corrected while the reader is open).
      scheduleMicrotask(() {
        if (!_disposed && _estimate == null) _follow.estimateAvailable(false);
      });
    } else {
      _follow.estimateAvailable(false);
    }
    _setMarker(null);
    if (key == null || playback == null) return;
    try {
      _estimateSub =
          _watcher(
            bookId: bookId,
            audioChapter: audio,
            index: index,
            origin: playback.origin,
            durationMs: playback.durationMs,
            textChapter: target,
          ).listen(
            (estimate) {
              if (_disposed || _estimateKey != key) return;
              _estimate = estimate;
              _correctionDue = false;
              _follow.estimateAvailable(estimate.hasEstimate);
              _sample();
            },
            onError: (Object e) =>
                logCompanionTextProblem('The estimate failed', e),
          );
    } on Object catch (e) {
      logCompanionTextProblem('The estimate failed', e);
    }
  }

  // ---------------------------------------------------------------- sampling

  bool get _active => !_disposed && _shown && _resumed;

  void _ensureTimer() {
    if (!_active) {
      _stopTimer();
      return;
    }
    _timer ??= Timer.periodic(autoScrollSamplePeriod, (_) => _tick());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _tick() {
    _correctionDue = false;
    if (_onArrival != null && ++_arrivalTicks > _arrivalLimit) {
      _onArrival = null;
    }
    final playback = _playback;
    _sample();
    final still =
        playback == null ||
        (!playback.playing && playback.positionMs == _previousTickMs);
    _previousTickMs = playback?.positionMs;
    if (still &&
        _onArrival == null &&
        !_policy.hasPending &&
        !_policy.commandInFlight) {
      _stopTimer();
    }
  }

  void _setMarker(ReaderMarker? marker) {
    _reader.setMarker(marker);
  }

  /// Tells the reader where the audio is now, without asking the policy.
  void _syncMarker() {
    if (!_active || _sentTo != null || _correctionDue) return;
    final playback = _playback;
    final estimate = _estimate;
    if (playback == null ||
        estimate == null ||
        _follow.state.audioChapter != playback.audioChapter) {
      return;
    }
    _mark(estimate, playback);
  }

  /// Tells the reader the place of [estimate] for [playback] and returns it.
  EstimatedPosition? _mark(
    ChapterEstimate estimate,
    AutoScrollPlayback playback,
  ) {
    final position = estimate.at(playback.positionMs);
    final start = estimate.matchedChapter;
    if (position != null) {
      _setMarker(
        ReaderMarker(
          chapter: position.chapter,
          block: position.block,
          fraction: position.blockFraction,
        ),
      );
    } else if (estimate.kind == EstimateKind.startOnly && start != null) {
      _setMarker(ReaderMarker(chapter: start, block: 0, fraction: 0));
    } else {
      _setMarker(null);
    }
    return position;
  }

  void _sample() {
    if (!_active) return;
    try {
      _sampleOnce();
    } on Object catch (e) {
      logCompanionTextProblem('Auto-scroll missed a sample', e);
    }
  }

  void _sampleOnce() {
    if (_sentTo != null || _correctionDue) return;
    final state = _follow.state;
    final playback = _playback;
    final estimate = _estimate;
    if (estimate == null) {
      _setMarker(null);
      return;
    }
    final inSync =
        playback != null && state.audioChapter == playback.audioChapter;
    if (!inSync) return;
    samples++;
    final position = _mark(estimate, playback);
    final startOnly =
        position == null && estimate.kind == EstimateKind.startOnly
        ? estimate.matchedChapter
        : null;
    if (!_reader.isReady) return;
    final viewport = position == null
        ? const ViewportFacts.notLaidOut()
        : _reader.viewportFacts(
            position.chapter,
            position.block,
            position.blockFraction,
          );
    final command = _policy.sample(
      following: state.following,
      position: position,
      startOnlyChapter: startOnly,
      viewport: viewport,
      jumpInFlight: state.jumpPending,
      reducedMotion: _reducedMotion(),
    );
    if (command != null) {
      unawaited(_execute(command));
    } else if (position != null &&
        !state.jumpPending &&
        !_policy.commandInFlight &&
        !_policy.hasPending) {
      _arrivedNow();
    }
    // A new estimate is sampled also when the timer has stopped (a place found
    // or taken back while the audio stands still). What the policy still waits
    // for is asked for again, or the text would never get there.
    if (_policy.hasPending || _policy.commandInFlight) _ensureTimer();
  }

  Future<void> _execute(ScrollCommand command) async {
    _inFlight = command.id;
    ReaderPlacement result;
    try {
      result = await _reader.placeAt(
        chapter: command.chapter,
        block: command.block,
        fraction: command.blockFraction,
        anchor: command.viewportAnchor,
        animated: command.animated,
        duration: command.duration,
      );
    } on Object catch (e) {
      logCompanionTextProblem('An automatic scroll failed', e);
      result = ReaderPlacement.unavailable;
    }
    if (_disposed || _inFlight != command.id) return;
    _inFlight = null;
    if (result == ReaderPlacement.interrupted) {
      _policy.scrollInterrupted(command.id);
    } else {
      _policy.scrollFinished(command.id);
      if (result == ReaderPlacement.finished) _arrivedNow();
    }
  }
}
