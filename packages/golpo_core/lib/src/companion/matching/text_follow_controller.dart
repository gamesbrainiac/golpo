/// The Text tab's follow mode as a pure state machine (add-companion-texts
/// task 3.10, design D9 and D16).
///
/// The controller owns no reader, timer or stream of its own making: the UI
/// feeds it inputs (audio chapter changes, matches, reader scroll reports,
/// the indicator tap, tab changes) and reads back an immutable
/// [TextFollowState] and [FollowJump] commands. It never calls the reader;
/// everything is synchronous and deterministic given the inputs.
///
/// Rules (all tested in `test/companion/matching/follow_test.dart`):
/// - There is only [FollowMode.following] and [FollowMode.free].
/// - While following and the Text tab is open, entering an audio chapter
///   that has a match issues ONE jump to the matched text chapter. Entering
///   an unmatched audio chapter issues nothing: the reader stays and the
///   state carries the note and a disabled indicator.
/// - Any user scroll, contents pick or internal link sets free. A scroll the
///   controller's own jump caused is reported as not by the user and never
///   does. A user scroll while a jump is in flight wins: free, the jump is
///   forgotten (its late settle is ignored) and queued targets are dropped.
/// - Free never issues a jump on audio chapter changes or match changes.
/// - Only the indicator toggle, switching Cover and back to Text, and
///   "Listen from this chapter" set following again.
/// - One jump is in flight at a time; audio chapters entered meanwhile
///   coalesce to the last one, issued when the jump settles.
library;

import 'dart:async';

import 'match_store.dart';

/// Which of the two states the reader is in.
enum FollowMode {
  /// The reader moves to the matched text chapter with the audio.
  following,

  /// The text stays where the user left it, whatever the audio does.
  free,
}

/// Whether the audio chapter being played has a text to follow.
enum FollowAvailability {
  /// The playing audio chapter is matched.
  available,

  /// The playing audio chapter has no match.
  unmatchedChapter,

  /// The book has no match list at all (no text linked, or not matched yet).
  noMatches,

  /// The audio chapter is not known yet.
  unknownAudio,
}

/// Why a jump was issued.
enum FollowJumpReason {
  /// Following, and the audio entered a matched chapter.
  audioChapter,

  /// The matches changed under a following reader and the target moved.
  retarget,

  /// The indicator was tapped while off.
  toggle,

  /// The Text tab was shown again after Cover.
  tabReturn,

  /// The Text tab opened for the first time: the estimated paragraph.
  openEstimate,

  /// The Text tab opened and the saved reading position wins.
  openSaved,
}

/// The indicator's label when the playing chapter has no match.
const String kFollowNoMatchLabel = 'No matching text for this audio chapter';

/// The persistent note in the reader for an audio chapter without a match.
const String kFollowNoMatchNote = 'No matching text for this chapter';

/// The label while following when no estimate exists.
const String kFollowingLabel = 'Following the audio chapter';

/// The label while following with an estimate, and of the toggle when off.
const String kEstimatedPositionLabel = 'Estimated position';

/// A reader move the controller asks the UI to make.
final class FollowJump {
  /// Creates a jump.
  const FollowJump({
    required this.id,
    required this.textChapter,
    required this.audioChapter,
    required this.reason,
    this.savedLocation,
    this.announce = false,
  });

  /// Correlates [TextFollowController.jumpSettled] with this jump.
  final int id;

  /// The text chapter to show.
  final int textChapter;

  /// The audio chapter this follows.
  final int audioChapter;

  /// Why.
  final FollowJumpReason reason;

  /// For [FollowJumpReason.openSaved]: where the reader was saved.
  final TextFollowLocation? savedLocation;

  /// Whether to announce the change politely to screen readers.
  final bool announce;

  /// Whether the reader should go to the estimated paragraph of the chapter
  /// (its start when no estimate exists) rather than a saved place.
  bool get toEstimate => savedLocation == null;

  @override
  String toString() =>
      'FollowJump(#$id text $textChapter for audio $audioChapter, $reason)';
}

/// A saved reading place as the controller needs it (the chapter decides;
/// block and offset are handed back untouched in [FollowJump.savedLocation]).
final class TextFollowLocation {
  /// Creates a location.
  const TextFollowLocation({
    required this.chapterIndex,
    this.blockIndex = 0,
    this.charOffset = 0,
  });

  /// Text chapter index.
  final int chapterIndex;

  /// Top-level block of the chapter.
  final int blockIndex;

  /// Characters into the block.
  final int charOffset;

  @override
  bool operator ==(Object other) =>
      other is TextFollowLocation &&
      other.chapterIndex == chapterIndex &&
      other.blockIndex == blockIndex &&
      other.charOffset == charOffset;

  @override
  int get hashCode => Object.hash(chapterIndex, blockIndex, charOffset);
}

/// The match of every audio chapter: index is the audio chapter index, the
/// value the text chapter index or null when unmatched. Uncertain matches
/// follow like confident ones (the user is told on the match card).
final class FollowMatches {
  /// Creates matches from a list indexed by audio chapter.
  const FollowMatches(this.textForAudio);

  /// No matches at all.
  static const none = FollowMatches([]);

  /// Builds matches from stored rows (one per audio chapter).
  factory FollowMatches.fromRows(Iterable<MatchRow> rows) {
    final list = <int?>[];
    for (final row in rows) {
      while (list.length <= row.audio) {
        list.add(null);
      }
      list[row.audio] = row.text;
    }
    return FollowMatches(List.unmodifiable(list));
  }

  /// Text chapter per audio chapter index.
  final List<int?> textForAudio;

  /// Whether there is no match list.
  bool get isEmpty => textForAudio.isEmpty;

  /// The text chapter matched to [audio], or null.
  int? textFor(int? audio) {
    if (audio == null || audio < 0 || audio >= textForAudio.length) {
      return null;
    }
    return textForAudio[audio];
  }

  /// The audio chapter matched to text chapter [text] (the lowest audio
  /// index when several are), or null: the reverse of [textFor].
  int? audioFor(int? text) {
    if (text == null) return null;
    final index = textForAudio.indexOf(text);
    return index < 0 ? null : index;
  }

  @override
  bool operator ==(Object other) =>
      other is FollowMatches && _same(other.textForAudio, textForAudio);

  @override
  int get hashCode => Object.hashAll(textForAudio);

  static bool _same(List<int?> a, List<int?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// What the follow indicator shows.
final class FollowIndicator {
  /// Creates an indicator.
  const FollowIndicator({
    required this.label,
    required this.on,
    required this.enabled,
  });

  /// The text label (never colour alone).
  final String label;

  /// Whether the toggle is on.
  final bool on;

  /// Whether tapping does anything.
  final bool enabled;

  @override
  bool operator ==(Object other) =>
      other is FollowIndicator &&
      other.label == label &&
      other.on == on &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(label, on, enabled);

  @override
  String toString() => 'FollowIndicator("$label", on: $on, enabled: $enabled)';
}

/// The immutable state the UI renders.
final class TextFollowState {
  /// Creates a state.
  const TextFollowState({
    required this.mode,
    required this.availability,
    required this.audioChapter,
    required this.targetTextChapter,
    required this.readerChapter,
    required this.jumpPending,
    required this.textOpen,
    required this.hasEstimate,
  });

  /// The starting state.
  static const initial = TextFollowState(
    mode: FollowMode.following,
    availability: FollowAvailability.noMatches,
    audioChapter: null,
    targetTextChapter: null,
    readerChapter: null,
    jumpPending: false,
    textOpen: false,
    hasEstimate: false,
  );

  /// Following or free.
  final FollowMode mode;

  /// Whether the playing audio chapter has a match.
  final FollowAvailability availability;

  /// The playing audio chapter, if known.
  final int? audioChapter;

  /// The text chapter matched to [audioChapter], if any.
  final int? targetTextChapter;

  /// The text chapter at the top of the reader as last reported or jumped
  /// to, if known.
  final int? readerChapter;

  /// Whether a jump is in flight (issued, not yet settled).
  final bool jumpPending;

  /// Whether the Text tab is showing.
  final bool textOpen;

  /// Whether an estimate exists inside the chapter (picks the label).
  final bool hasEstimate;

  /// Whether the reader is following.
  bool get following => mode == FollowMode.following;

  /// The indicator: disabled with the explanatory label when the playing
  /// chapter has no match; otherwise on while following and off when free.
  FollowIndicator get indicator {
    if (_noText) {
      return const FollowIndicator(
        label: kFollowNoMatchLabel,
        on: false,
        enabled: false,
      );
    }
    if (following) {
      return FollowIndicator(
        label: hasEstimate ? kEstimatedPositionLabel : kFollowingLabel,
        on: true,
        enabled: true,
      );
    }
    return const FollowIndicator(
      label: kEstimatedPositionLabel,
      on: false,
      enabled: true,
    );
  }

  /// The persistent reader note, or null.
  String? get note => _noText ? kFollowNoMatchNote : null;

  /// Whether the playing chapter has no text to follow. A chapter without a
  /// match that has an estimate has one: the one-file audiobook without
  /// chapters, opted in to the whole-book estimate (its stored match list is
  /// one row without a text chapter), which is estimated over the whole text.
  bool get _noText =>
      (availability == FollowAvailability.unmatchedChapter ||
          availability == FollowAvailability.noMatches) &&
      !(targetTextChapter == null && hasEstimate);

  TextFollowState _copy({
    FollowMode? mode,
    FollowAvailability? availability,
    int? Function()? audioChapter,
    int? Function()? targetTextChapter,
    int? Function()? readerChapter,
    bool? jumpPending,
    bool? textOpen,
    bool? hasEstimate,
  }) => TextFollowState(
    mode: mode ?? this.mode,
    availability: availability ?? this.availability,
    audioChapter: audioChapter != null ? audioChapter() : this.audioChapter,
    targetTextChapter: targetTextChapter != null
        ? targetTextChapter()
        : this.targetTextChapter,
    readerChapter: readerChapter != null ? readerChapter() : this.readerChapter,
    jumpPending: jumpPending ?? this.jumpPending,
    textOpen: textOpen ?? this.textOpen,
    hasEstimate: hasEstimate ?? this.hasEstimate,
  );

  @override
  bool operator ==(Object other) =>
      other is TextFollowState &&
      other.mode == mode &&
      other.availability == availability &&
      other.audioChapter == audioChapter &&
      other.targetTextChapter == targetTextChapter &&
      other.readerChapter == readerChapter &&
      other.jumpPending == jumpPending &&
      other.textOpen == textOpen &&
      other.hasEstimate == hasEstimate;

  @override
  int get hashCode => Object.hash(
    mode,
    availability,
    audioChapter,
    targetTextChapter,
    readerChapter,
    jumpPending,
    textOpen,
    hasEstimate,
  );

  @override
  String toString() =>
      'TextFollowState($mode, $availability, audio $audioChapter, '
      'target $targetTextChapter, reader $readerChapter, '
      'pending $jumpPending, open $textOpen)';
}

/// The follow state machine. See the library comment for the rules.
class TextFollowController {
  /// Creates a controller in the following state with the Text tab closed.
  TextFollowController();

  final StreamController<TextFollowState> _states =
      StreamController<TextFollowState>.broadcast(sync: true);
  final StreamController<FollowJump> _commands =
      StreamController<FollowJump>.broadcast(sync: true);
  final List<StreamSubscription<Object?>> _bound = [];

  TextFollowState _state = TextFollowState.initial;
  FollowMatches _matches = FollowMatches.none;
  String? _bookId;
  bool _everOpened = false;
  int _nextId = 1;
  int? _inFlightId;

  /// The jump that waits for the one in flight (the latest audio chapter
  /// entered meanwhile), or null.
  _Queued? _queued;

  /// The text chapter of the last jump issued while following, so the same
  /// target is not issued twice.
  int? _lastJumpedText;

  /// The current state.
  TextFollowState get state => _state;

  /// State changes (only real changes), delivered synchronously.
  Stream<TextFollowState> get states => _states.stream;

  /// Jumps for the UI to carry out, delivered synchronously.
  Stream<FollowJump> get commands => _commands.stream;

  /// Feeds the controller from streams (the engine's chapter index and the
  /// matches); returns nothing, [dispose] cancels them.
  void bind({Stream<int?>? audioChapters, Stream<FollowMatches>? matches}) {
    if (audioChapters != null) {
      _bound.add(audioChapters.listen(audioChapterChanged));
    }
    if (matches != null) {
      _bound.add(matches.listen(matchesChanged));
    }
  }

  /// Cancels bound streams and closes the output streams.
  Future<void> dispose() async {
    for (final s in _bound) {
      await s.cancel();
    }
    _bound.clear();
    await _states.close();
    await _commands.close();
  }

  // ------------------------------------------------------------------ inputs

  /// A different book is shown (or none): everything resets, following.
  void bookChanged(String? bookId) {
    if (bookId == _bookId) return;
    _bookId = bookId;
    _matches = FollowMatches.none;
    _everOpened = false;
    _inFlightId = null;
    _queued = null;
    _lastJumpedText = null;
    _set(TextFollowState.initial);
  }

  /// Playback entered audio chapter [index] (null: unknown). Equal values
  /// are ignored. Following with the Text tab open: jumps to its match, if
  /// any; free: only the state changes.
  void audioChapterChanged(int? index) {
    if (index == _state.audioChapter) return;
    _setPlaying(index);
    _followIfNeeded(FollowJumpReason.audioChapter, announce: true);
  }

  /// The matches changed (re-match, manual edit). Following re-targets when
  /// the playing chapter's match moved; free never moves.
  void matchesChanged(FollowMatches matches) {
    if (matches == _matches) return;
    _matches = matches;
    _setPlaying(_state.audioChapter);
    _followIfNeeded(FollowJumpReason.retarget, announce: false);
  }

  /// Whether an estimate exists inside the chapter (only picks the label).
  void estimateAvailable(bool available) {
    if (available == _state.hasEstimate) return;
    _set(_state._copy(hasEstimate: available));
  }

  /// The Text tab was shown. The first time (per book) the open rule applies:
  /// the estimated paragraph of the chapter matched to the playing audio
  /// chapter, unless [saved] lies in that chapter and [savedWhileFree] says
  /// the user was reading by hand (not following) when it was saved; then
  /// the saved place wins. Later times (Cover and back to Text) always set
  /// following and go to the estimated paragraph, whatever [saved] says.
  /// Either way the reader ends up following.
  void textOpened({TextFollowLocation? saved, bool savedWhileFree = false}) {
    if (_state.textOpen) return;
    final first = !_everOpened;
    _everOpened = true;
    _inFlightId = null;
    _queued = null;
    _lastJumpedText = null;
    _set(_state._copy(mode: FollowMode.following, textOpen: true));
    final target = _state.targetTextChapter;
    final audio = _state.audioChapter;
    if (target == null || audio == null) return;
    if (first &&
        saved != null &&
        savedWhileFree &&
        saved.chapterIndex == target) {
      _issue(
        textChapter: target,
        audio: audio,
        reason: FollowJumpReason.openSaved,
        saved: saved,
      );
    } else {
      _issue(
        textChapter: target,
        audio: audio,
        reason: first
            ? FollowJumpReason.openEstimate
            : FollowJumpReason.tabReturn,
      );
    }
  }

  /// The Text tab was left (Cover shown). Nothing moves while it is closed;
  /// the mode is kept until the tab is shown again, which sets following.
  void textClosed() {
    if (!_state.textOpen) return;
    _inFlightId = null;
    _queued = null;
    _set(_state._copy(textOpen: false, jumpPending: false));
  }

  /// The reader reports it is at the top of [textChapter]. [byUser] is true
  /// for a scroll, drag or fling by the user (inside or beyond the chapter)
  /// and false for the movement of a jump the controller asked for or of
  /// the layout settling. A user scroll sets free and drops any jump in
  /// flight; a programmatic one only updates [TextFollowState.readerChapter].
  void readerScrolled(int textChapter, {required bool byUser}) {
    if (!_state.textOpen) return;
    if (byUser) {
      _goFree(readerChapter: textChapter);
    } else if (textChapter != _state.readerChapter) {
      _set(_state._copy(readerChapter: () => textChapter));
    }
  }

  /// The user picked a chapter in the text contents or followed an internal
  /// link to [textChapter]: free, the text stays where the user went.
  void userNavigated(int textChapter) {
    if (!_state.textOpen) return;
    _goFree(readerChapter: textChapter);
  }

  /// The indicator was tapped. Following: free, text stays. Free: following,
  /// and the reader goes to the estimated paragraph of the matched chapter.
  /// Disabled (no match for the playing chapter) or text closed: ignored.
  void indicatorTapped() {
    if (!_state.textOpen || !_state.indicator.enabled) return;
    if (_state.following) {
      _goFree();
    } else {
      _set(_state._copy(mode: FollowMode.following));
      _lastJumpedText = null;
      _followIfNeeded(FollowJumpReason.toggle, announce: false);
    }
  }

  /// "Listen from this chapter" was activated for [audioChapter]: sets
  /// following. The reader already shows its matched text chapter, so the
  /// audio chapter change that follows issues no jump.
  void listenFromChapter(int audioChapter) {
    final match = _matches.textFor(audioChapter);
    _lastJumpedText = match;
    _inFlightId = null;
    _queued = null;
    _set(_state._copy(mode: FollowMode.following, jumpPending: false));
  }

  /// The UI finished the jump with [id] (the reader reached the place or
  /// gave up). Stale ids (a jump the user overrode) are ignored. Issues the
  /// queued target, if any.
  void jumpSettled(int id) {
    if (_inFlightId != id) return;
    _inFlightId = null;
    final queued = _queued;
    _queued = null;
    _set(_state._copy(jumpPending: false));
    if (queued != null && _state.textOpen && _state.following) {
      final target = _state.targetTextChapter;
      final audio = _state.audioChapter;
      if (target != null && audio != null && target != _lastJumpedText) {
        _issue(
          textChapter: target,
          audio: audio,
          reason: queued.reason,
          announce: queued.announce,
        );
      }
    }
  }

  // ----------------------------------------------------------------- helpers

  void _setPlaying(int? audio) {
    final target = _matches.textFor(audio);
    final availability = audio == null
        ? FollowAvailability.unknownAudio
        : _matches.isEmpty
        ? FollowAvailability.noMatches
        : target == null
        ? FollowAvailability.unmatchedChapter
        : FollowAvailability.available;
    _set(
      _state._copy(
        availability: availability,
        audioChapter: () => audio,
        targetTextChapter: () => target,
      ),
    );
  }

  /// Issues (or queues, or skips) a jump to the current target while
  /// following with the Text tab open.
  void _followIfNeeded(FollowJumpReason reason, {required bool announce}) {
    final s = _state;
    if (!s.textOpen || !s.following) return;
    final target = s.targetTextChapter;
    final audio = s.audioChapter;
    if (target == null || audio == null) return;
    final forced =
        reason == FollowJumpReason.toggle ||
        reason == FollowJumpReason.tabReturn;
    if (!forced && target == _lastJumpedText) return;
    if (_inFlightId != null) {
      _queued = _Queued(reason, announce);
      return;
    }
    _issue(
      textChapter: target,
      audio: audio,
      reason: reason,
      announce: announce,
    );
  }

  void _issue({
    required int textChapter,
    required int audio,
    required FollowJumpReason reason,
    TextFollowLocation? saved,
    bool announce = false,
  }) {
    final id = _nextId++;
    _inFlightId = id;
    _queued = null;
    _lastJumpedText = textChapter;
    _set(
      _state._copy(
        jumpPending: true,
        readerChapter: () => saved?.chapterIndex ?? textChapter,
      ),
    );
    _commands.add(
      FollowJump(
        id: id,
        textChapter: textChapter,
        audioChapter: audio,
        reason: reason,
        savedLocation: saved,
        announce: announce,
      ),
    );
  }

  void _goFree({int? readerChapter}) {
    _inFlightId = null;
    _queued = null;
    _lastJumpedText = null;
    _set(
      _state._copy(
        mode: FollowMode.free,
        jumpPending: false,
        readerChapter: readerChapter == null ? null : () => readerChapter,
      ),
    );
  }

  void _set(TextFollowState next) {
    if (next == _state) return;
    _state = next;
    _states.add(next);
  }
}

final class _Queued {
  const _Queued(this.reason, this.announce);

  final FollowJumpReason reason;
  final bool announce;
}
