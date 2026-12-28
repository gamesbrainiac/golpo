/// When and where the Text tab scrolls on its own while following the audio
/// (add-companion-texts task 3.20, design "Scroll policy").
///
/// [AutoScrollPolicy] is a deterministic state machine with an injected
/// clock. The app samples it about once a second ([kAutoScrollSampleRate])
/// with the follow state, the estimated position and what the viewport shows,
/// and carries out the single [ScrollCommand] it may return. Commands address
/// a block and a fraction of it, never pixels; the reader's own landing logic
/// turns them into an offset.
///
/// Rules:
/// - Free never moves: no command, any pending need dropped, including on
///   audio chapter changes.
/// - A scroll is issued only when the estimated place leaves the comfortable
///   zone ([kAutoScrollZoneTop] to [kAutoScrollZoneBottom] of the viewport
///   height), at least [kAutoScrollMinInterval] after the last scroll. A need
///   that arises earlier waits and is issued when the interval has passed
///   (and only if it still exists then).
/// - A backward move (earlier place than the previous sample, a seek) scrolls
///   only when the block or, in a block taller than the viewport, the place in
///   it is out of view.
/// - The target puts the block at [kAutoScrollAnchor] of the viewport, with a
///   [kAutoScrollDuration] ease-out, or instantly when reduced motion is on.
/// - Seeks are not detected as such: direction is the estimated place against
///   the previous sample's, so a seek and playback follow the same rules.
/// - Returning to following issues one immediate landing whatever the
///   interval; a chapter change lands at the new chapter's estimate.
/// - While a `FollowJump` of the follow controller is in flight the policy
///   issues nothing; when it settles the app calls [followJumpLanded], which
///   counts as the landing, so the two never both fire for one event.
/// - A very short chapter (start only) gets one landing at its start.
library;

import 'chapter_estimate.dart' show EstimatedPosition;

/// Position updates are sampled at this rate (Hz).
const int kAutoScrollSampleRate = 1;

/// The comfortable zone's top edge, as a fraction of the viewport height.
const double kAutoScrollZoneTop = 0.15;

/// The comfortable zone's bottom edge, as a fraction of the viewport height.
const double kAutoScrollZoneBottom = 0.65;

/// The least time between two scrolls.
const Duration kAutoScrollMinInterval = Duration(seconds: 2);

/// Where a scroll puts the estimated block, as a fraction of the viewport.
const double kAutoScrollAnchor = 0.30;

/// The length of an animated scroll (ease-out).
const Duration kAutoScrollDuration = Duration(milliseconds: 400);

/// Why a scroll was issued.
enum AutoScrollReason {
  /// The place left the comfortable zone while playing or after a forward
  /// seek.
  leftZone,

  /// A backward move that left the block, or the place in it, out of view.
  backwardOutOfView,

  /// The estimate moved into another text chapter.
  chapterChange,

  /// Following was turned on again: lands whatever the interval.
  refollow,

  /// A very short chapter: its start, once.
  chapterStart,
}

/// What the reader shows right now, supplied by the app with every sample.
final class ViewportFacts {
  /// Facts for a block that is laid out.
  const ViewportFacts({
    required double this.markerFraction,
    required this.blockInView,
  });

  /// The estimated block is not laid out (another chapter shown, or not
  /// built): treated as out of view and out of the zone.
  const ViewportFacts.notLaidOut() : markerFraction = null, blockInView = false;

  /// Where the estimated place (the end of the margin marker: the block's top
  /// plus its estimated fraction of its height) sits, as a fraction of the viewport height: 0 at the
  /// top, 1 at the bottom, below 0 or above 1 when off screen. Null when
  /// the block is not laid out.
  final double? markerFraction;

  /// Whether any part of the estimated block is on screen.
  final bool blockInView;

  bool get _placeInView {
    final m = markerFraction;
    return m != null && m >= 0 && m <= 1;
  }

  bool get _inZone {
    final m = markerFraction;
    return m != null && m >= kAutoScrollZoneTop && m <= kAutoScrollZoneBottom;
  }
}

/// One scroll for the reader to make.
final class ScrollCommand {
  /// Creates a command.
  const ScrollCommand({
    required this.id,
    required this.chapter,
    required this.block,
    required this.blockFraction,
    required this.animated,
    required this.reason,
  });

  /// Correlates [AutoScrollPolicy.scrollFinished] and
  /// [AutoScrollPolicy.scrollInterrupted].
  final int id;

  /// Text chapter (index in the word index's chapters).
  final int chapter;

  /// Block of that chapter.
  final int block;

  /// How far through the block, in `[0, 1]`.
  final double blockFraction;

  /// Where in the viewport the place goes: [kAutoScrollAnchor].
  double get viewportAnchor => kAutoScrollAnchor;

  /// Whether to ease ([duration], ease-out) rather than jump.
  final bool animated;

  /// The animation length, [Duration.zero] when not [animated].
  Duration get duration => animated ? kAutoScrollDuration : Duration.zero;

  /// Why.
  final AutoScrollReason reason;

  @override
  String toString() =>
      'ScrollCommand(#$id chapter $chapter block $block '
      '${blockFraction.toStringAsFixed(2)}, $reason, '
      '${animated ? 'ease-out' : 'instant'})';
}

/// The scroll policy; see the library comment.
final class AutoScrollPolicy {
  /// A policy reading time from [now] (any monotonic clock).
  AutoScrollPolicy({required this._now});

  final Duration Function() _now;

  int _nextId = 1;
  Duration? _lastScrollAt;
  int? _inFlightId;
  EstimatedPosition? _previous;
  int? _landedChapter;
  int? _landedStartOnly;
  int? _seenStartOnly;
  bool _wasFollowing = false;
  bool _refollow = true;
  bool _holdUntilInZone = false;
  bool _pending = false;

  /// Whether a need was seen but not yet issued (waiting for the interval).
  bool get hasPending => _pending;

  /// Whether a command was issued and not yet reported finished.
  bool get commandInFlight => _inFlightId != null;

  /// Following was turned on again (indicator, Cover and back, "Listen from
  /// this chapter"). The next sample lands immediately. A free to following
  /// change seen in [sample] does the same, so calling this is only needed
  /// when the mode did not visibly change.
  void refollowed() {
    _refollow = true;
    _holdUntilInZone = false;
  }

  /// The follow controller's jump settled. When [atEstimate] (the usual
  /// jump: it went to the estimated paragraph, or the chapter start) this is
  /// the landing: any pending need and the re-follow are satisfied and the
  /// interval restarts. When false (an `openSaved` jump: the saved place
  /// wins) nothing is issued until the estimated place has been seen inside
  /// the zone, so the saved place is not scrolled away from.
  void followJumpLanded({bool atEstimate = true}) {
    _refollow = false;
    _pending = false;
    _lastScrollAt = _now();
    _landedChapter = _previous?.chapter;
    _landedStartOnly = _seenStartOnly;
    if (!atEstimate) _holdUntilInZone = true;
  }

  /// The reader finished the commanded scroll [id].
  void scrollFinished(int id) {
    if (_inFlightId != id) return;
    _inFlightId = null;
    _lastScrollAt = _now();
  }

  /// The user took over during scroll [id] (the app also reports the user
  /// scroll to the follow controller, which sets free). Nothing is re-issued.
  void scrollInterrupted(int id) {
    if (_inFlightId != id) return;
    _inFlightId = null;
    _pending = false;
    _refollow = false;
  }

  /// One sample. Returns the scroll to make, or null.
  ///
  /// - [following] is the follow controller's mode.
  /// - [position] is `ChapterEstimate.at(ms)`, null when there is no
  ///   estimate; [startOnlyChapter] is the text chapter of a very short
  ///   (`EstimateKind.startOnly`) chapter, whose start is shown once.
  /// - [viewport] is what the reader shows now.
  /// - [jumpInFlight] is `TextFollowState.jumpPending`.
  /// - [reducedMotion] picks instant over animated commands.
  ScrollCommand? sample({
    required bool following,
    required EstimatedPosition? position,
    int? startOnlyChapter,
    required ViewportFacts viewport,
    bool jumpInFlight = false,
    bool reducedMotion = false,
  }) {
    final previous = _previous;
    if (position != null) _previous = position;
    if (!following) {
      _wasFollowing = false;
      _pending = false;
      _refollow = true;
      _holdUntilInZone = false;
      _inFlightId = null;
      _landedChapter = null;
      _landedStartOnly = null;
      return null;
    }
    if (!_wasFollowing) {
      _wasFollowing = true;
      _refollow = true;
    }
    _seenStartOnly = position == null ? startOnlyChapter : null;
    if (jumpInFlight) return null;

    final now = _now();
    final since = _lastScrollAt == null ? null : now - _lastScrollAt!;
    final intervalOver = since == null || since >= kAutoScrollMinInterval;

    if (position == null) {
      _pending = false;
      if (startOnlyChapter == null || _inFlightId != null) return null;
      if (!_refollow && _landedStartOnly == startOnlyChapter) return null;
      if (!_refollow && !intervalOver) {
        _pending = true;
        return null;
      }
      final c = _issue(
        chapter: startOnlyChapter,
        block: 0,
        fraction: 0,
        reducedMotion: reducedMotion,
        reason: _refollow
            ? AutoScrollReason.refollow
            : AutoScrollReason.chapterStart,
      );
      _landedStartOnly = startOnlyChapter;
      return c;
    }
    _landedStartOnly = null;

    if (_inFlightId != null) return null;

    final chapterChanged =
        _landedChapter != null && _landedChapter != position.chapter;
    final firstLanding = _landedChapter == null;

    if (_holdUntilInZone) {
      if (viewport._inZone && !chapterChanged) {
        _holdUntilInZone = false;
        _landedChapter = position.chapter;
      }
      return null;
    }

    AutoScrollReason? reason;
    if (_refollow) {
      reason = AutoScrollReason.refollow;
    } else if (chapterChanged || firstLanding) {
      reason = AutoScrollReason.chapterChange;
    } else if (!viewport._inZone) {
      final backward = previous != null && _before(position, previous);
      if (backward) {
        if (!viewport.blockInView || !viewport._placeInView) {
          reason = AutoScrollReason.backwardOutOfView;
        }
      } else {
        reason = AutoScrollReason.leftZone;
      }
    }
    if (reason == null) {
      _pending = false;
      return null;
    }
    if (reason != AutoScrollReason.refollow && !intervalOver) {
      _pending = true;
      return null;
    }
    return _issue(
      chapter: position.chapter,
      block: position.block,
      fraction: position.blockFraction,
      reducedMotion: reducedMotion,
      reason: reason,
    );
  }

  ScrollCommand _issue({
    required int chapter,
    required int block,
    required double fraction,
    required bool reducedMotion,
    required AutoScrollReason reason,
  }) {
    _pending = false;
    _refollow = false;
    _lastScrollAt = _now();
    _inFlightId = _nextId++;
    _landedChapter = reason == AutoScrollReason.chapterStart ? null : chapter;
    return ScrollCommand(
      id: _inFlightId!,
      chapter: chapter,
      block: block,
      blockFraction: fraction.clamp(0.0, 1.0),
      animated: !reducedMotion,
      reason: reason,
    );
  }

  static bool _before(EstimatedPosition a, EstimatedPosition b) {
    if (a.chapter != b.chapter) return a.chapter < b.chapter;
    if (a.block != b.block) return a.block < b.block;
    return a.blockFraction < b.blockFraction;
  }
}
