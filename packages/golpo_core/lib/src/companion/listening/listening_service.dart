/// Joins trigger, recogniser, search and store (change locate-by-listening,
/// design D5, D7 and D8).
///
/// One service per open Text tab. It is told what happens (the switch, the
/// app's life cycle, the tab, playback, the text) and asks nothing by itself:
/// there is no timer but the second after play or pause and the time limit of a
/// running recognition, and nothing at all while the switch is off.
///
/// * **One at a time.** While one runs none is started beside it: its answer is
///   the answer to what is pressed meanwhile, because its seconds stay true.
/// * **Cancel.** The switch, the background, a hidden tab, a seek, another
///   book or text end a recognition. Whatever still comes back afterwards
///   changes nothing, also when it was being stored.
/// * **Contradictions.** A point of the listener always wins, also one made
///   while the recognition ran ([HeardPointStore.add] looks inside its
///   transaction). Of two recognitions the newer wins.
/// * **Twice at most.** A recognition that failed for a passing reason is tried
///   once more, within the same time limit, never after a cancel, and not when
///   the device is hot or in low power mode.
/// * **Privacy.** The recognised words live in one local variable until the
///   search has answered. Neither [ListeningState] nor a reported problem
///   holds one; of a failure the problem has only names and codes. The same is
///   true of the [ListeningAttempt]s, which also count the words.
library;

import 'dart:async';

import 'package:sqlite3/common.dart' show SqliteException;

import '../../../library/db/library_database.dart';
import '../../../playback/clock.dart';
import '../../../playback/playback_state.dart';
import '../../../playback/sleep_timer.dart';
import '../link/link_types.dart' show TextCorrectionPoint;
import '../matching/audio_chapters.dart' show AudioChapterOrigin;
import '../matching/text_follow_controller.dart' show FollowMatches;
import '../position/chapter_estimate.dart';
import '../position/correction_points.dart';
import '../position/heard_points.dart';
import '../position/word_index.dart';
import 'heard_window.dart';
import 'listening_attempts.dart';
import 'listening_policy.dart';
import 'listening_result.dart';
import 'listening_setting.dart';
import 'listening_state.dart';
import 'listening_window.dart';
import 'speech_window_recogniser.dart';

/// Searches the linked text for [heard]. When [cancelled] completes the
/// answer is no longer wanted and the work should end.
typedef ListeningTextSearch = Future<ListeningResult> Function(
  HeardWindow heard,
  ChapterEstimate? estimate,
  Future<void> cancelled,
);

/// What the service needs of the linked text.
final class ListeningText {
  /// The facts of a text.
  const ListeningText({
    required this.textId,
    required this.language,
    required this.index,
    required this.matches,
    required this.search,
  });

  /// The text's id.
  final String textId;

  /// BCP 47 language of the text; of the app when the text does not say.
  final String language;

  /// Its word index.
  final WordIndex index;

  /// The chapter matches as they are now.
  final FollowMatches matches;

  /// Finds words in it.
  final ListeningTextSearch search;
}

/// See the library comment.
final class ListeningService {
  /// A service for [bookId], over the library [database].
  ListeningService({
    required this.bookId,
    required this._recogniser,
    required this._database,
    required this._sleepTimer,
    this._clock = const SystemClock(),
    this._onProblem,
    this._attempts,
    Set<String>? unsuitableFiles,
    this._timeLimit = ListeningPolicy.timeLimit,
  }) : _heard = HeardPointStore(_database),
       _own = CorrectionPointStore(_database),
       _estimates = ChapterEstimateSource(_database),
       _wholeBook = WholeBookEstimateStore(_database),
       _unsuitableFiles = unsuitableFiles ?? {};

  /// The book of the player.
  final String bookId;

  final SpeechWindowRecogniser _recogniser;
  final LibraryDatabase _database;
  final SleepTimerState Function() _sleepTimer;
  final Clock _clock;
  final void Function(String problem)? _onProblem;
  final ListeningAttemptLog? _attempts;
  final Duration _timeLimit;
  final HeardPointStore _heard;
  final CorrectionPointStore _own;
  final ChapterEstimateSource _estimates;
  final WholeBookEstimateStore _wholeBook;

  // Locations of files the device cannot use. Given by the owner of the
  // service, they outlive it, so that a file is asked about once a session.
  final Set<String> _unsuitableFiles;

  /// A position that moved this much more than playing explains was a seek.
  static const _seekTolerance = Duration(seconds: 2);

  /// Another chapter is offered only for a hit this clear ...
  static const _clearHit = 0.8;

  /// ... and not this near to the ends of the audio chapter, where a chapter
  /// mark that is a little off already sounds like the neighbour.
  static const _chapterEdge = Duration(seconds: 30);

  final _states = StreamController<ListeningState>.broadcast();
  ListeningState _state = const ListeningState();

  bool _enabled = false;
  bool _foreground = true;
  bool _textShown = false;
  bool _disposed = false;
  ListeningText? _text;
  PlaybackState? _playback;
  DateTime? _playbackAt;

  Timer? _pressTimer;
  bool _openedPending = false;
  _Run? _run;
  Future<void> _last = Future.value();

  // The expiry of the sleep timer that playing on has already answered.
  SleepTimerState? _wokenFrom;

  // Where the last attempt was.
  ({int chapter, int ms})? _tried;

  final Set<int> _refused = {};

  /// What the Text tab is told now.
  ListeningState get state => _state;

  /// [state] on every change.
  Stream<ListeningState> get states => _states.stream;

  /// Whether a recognition is running.
  bool get isListening => _run != null;

  /// Completes when the recognition that is running has ended, and its last
  /// answer has been dropped if it was cancelled.
  Future<void> get settled => _last;

  // ------------------------------------------------------------------ inputs

  /// The switch in Settings.
  set enabled(bool value) {
    if (_disposed || value == _enabled) return;
    _enabled = value;
    _tried = null;
    if (value) return;
    _openedPending = false;
    _cancel();
    // Places already found stay; there is nothing left to say about them.
    _emit(const ListeningState());
  }

  /// Whether the app is in the foreground with the screen on.
  set foreground(bool value) {
    if (_disposed || value == _foreground) return;
    _foreground = value;
    if (!value) _cancel();
  }

  /// Whether the Text tab is showing.
  set textShown(bool value) {
    if (_disposed || value == _textShown) return;
    _textShown = value;
    if (value) {
      _openedPending = true;
      _tryOpened();
    } else {
      _openedPending = false;
      _cancel();
    }
  }

  /// The linked text, or null while it cannot be searched.
  void textChanged(ListeningText? next) {
    if (_disposed) return;
    final before = _text;
    _text = next;
    final run = _run;
    if (run != null && !run.fits(next)) _cancel();
    if (before?.textId != next?.textId && before != null) {
      _tried = null;
      _refused.clear();
      _emit(const ListeningState());
    }
    final offered = _state.suggestion;
    if (offered != null &&
        next != null &&
        next.matches.textFor(offered.audioChapter) == offered.textChapter) {
      _emit(ListeningState(status: _state.status, blocked: _state.blocked));
    }
    _tryOpened();
  }

  /// Playback as the engine reports it, or null when nothing is loaded.
  void playbackChanged(PlaybackState? next) {
    if (_disposed) return;
    final before = _playback;
    final at = _clock.now();
    final passed = at.difference(_playbackAt ?? at);
    _playbackAt = at;
    if (next == null || next.bookId != bookId || next.timeline == null) {
      _playback = null;
      if (before == null) return;
      _cancel();
      _tried = null;
      _emit(const ListeningState());
      return;
    }
    _playback = next;
    if (before != null) {
      final moved = next.position - before.position;
      final played = before.isPlaying ? passed * before.speed : Duration.zero;
      if (moved < -_seekTolerance || moved > played + _seekTolerance) {
        // Playing on after a longer pause goes back a few seconds first: the
        // play that follows may listen there.
        _cancel(tried: false);
      }
    }
    final played = before?.isPlaying ?? false;
    if (next.isPlaying && !played) {
      final sleep = _sleepTimer();
      _wokenFrom = sleep.status == SleepTimerStatus.expired ? sleep : null;
      // A book that plays already when it is first seen: nobody pressed.
      if (before != null) _pressed(ListeningTrigger.play);
    } else if (next.status == PlaybackStatus.paused && played) {
      _pressed(ListeningTrigger.pause);
    }
    final offered = _state.suggestion;
    if (offered != null && offered.audioChapter != next.chapterIndex) {
      _emit(ListeningState(status: _state.status, blocked: _state.blocked));
    }
    _tryOpened();
  }

  /// Play or pause was pressed, here, on a headset or in the system's
  /// controls.
  void _pressed(ListeningTrigger trigger) {
    _pressTimer?.cancel();
    _pressTimer = null;
    final run = _run;
    if (run != null) {
      if (!_sleepTimerActs()) run.pressed = true;
      return;
    }
    if (ListeningPolicy.skip(trigger, _facts(_window())) != null) return;
    _pressTimer = _clock.schedule(ListeningPolicy.pressDelay, () {
      _pressTimer = null;
      _begin(trigger);
    });
  }

  /// The tab was opened: listens as soon as the text and the audio are known.
  void _tryOpened() {
    if (!_openedPending || !_textShown) return;
    if (!_enabled) {
      _openedPending = false;
      return;
    }
    if (_text == null || _playback == null) return;
    _openedPending = false;
    _begin(ListeningTrigger.textOpened);
  }

  // ----------------------------------------------------------------- actions

  /// Lets the system ask for its permission and load the language data of the
  /// text, whose language need not be the one the switch in Settings asked
  /// about, and then looks for the place. Call it only after the listener
  /// agreed. Null, or why the text still cannot be listened to.
  Future<ListeningProblem?> prepareLanguage() async {
    final text = _text;
    if (_disposed || !_enabled || text == null) {
      return ListeningProblem.notReady;
    }
    final linked = await linkedTextLanguages(_database);
    if (_disposed || !_enabled) return ListeningProblem.notReady;
    final support = await _recogniser.prepare(
      text.language,
      languagesInUse: {text.language, ...linked},
    );
    if (_disposed) return ListeningProblem.notReady;
    _noteBlocked(support);
    if (support == SpeechSupport.ready) {
      unawaited(_begin(ListeningTrigger.textOpened));
    }
    return _problemOfSupport(support);
  }

  /// "Not now": the line goes and does not come back for this audio chapter.
  void refuseSuggestion() {
    final offered = _state.suggestion;
    if (offered == null) return;
    _refused.add(offered.audioChapter);
    _emit(ListeningState(status: _state.status, blocked: _state.blocked));
  }

  /// "Match this chapter" was carried out as a correction of the match: the
  /// line goes, and the place that was heard is stored for the new match.
  Future<void> suggestionMatched(ChapterSuggestion accepted) async {
    if (_disposed) return;
    _emit(ListeningState(status: _state.status, blocked: _state.blocked));
    final chapters = _text?.index.chapters;
    if (chapters == null || accepted.textChapter >= chapters.length) return;
    await _heard.add(
      bookId: bookId,
      audioChapter: accepted.audioChapter,
      audioMs: accepted.audioMs,
      word: accepted.wordOffset,
      chapter: chapters[accepted.textChapter],
      durationMs: accepted.chapterMs,
      now: _clock.now(),
    );
  }

  /// Ends everything.
  Future<void> dispose() async {
    if (_disposed) return;
    _cancel();
    _disposed = true;
    await _states.close();
  }

  // --------------------------------------------------------------- one run

  ListeningWindow? _window() {
    final playback = _playback;
    final timeline = playback?.timeline;
    if (timeline == null) return null;
    return ListeningWindow.before(timeline, playback!.position);
  }

  /// What is known now; for [_run] once there is one.
  ListeningFacts _facts(
    ListeningWindow? window, {
    SpeechSupport? support,
    bool? wholeBookOff,
    bool? hasEstimate,
    bool? pointNear,
    DeviceLoad? load,
  }) {
    final playback = _playback;
    final files = playback?.availability?.files;
    final tried = _tried;
    return ListeningFacts(
      enabled: _enabled,
      foreground: _foreground,
      textShown: _textShown,
      hasAudio: window != null,
      hasText: _text != null,
      playing: _run != null ? null : playback?.isPlaying ?? false,
      sleepTimer: _sleepTimerActs(),
      wholeBookOff: wholeBookOff,
      onDevice:
          window != null &&
          (files == null || files.contains(window.fileIndex)) &&
          window.fileIndex < (playback?.book?.files.length ?? 0),
      fileUnsuitable:
          window != null && _unsuitableFiles.contains(_locationOf(window)),
      windowLength: window?.duration ?? Duration.zero,
      triedHere:
          window != null &&
          tried != null &&
          tried.chapter == window.audioChapter &&
          (tried.ms - window.positionMs).abs() <
              ListeningPolicy.nearAttempt.inMilliseconds,
      support: support,
      hasEstimate: hasEstimate,
      pointNear: pointNear,
      load: load,
    );
  }

  /// Where the file of [window] is, exactly as the player has it.
  String? _locationOf(ListeningWindow window) {
    final files = _playback?.book?.files;
    if (files == null || window.fileIndex >= files.length) return null;
    return files[window.fileIndex].location;
  }

  /// The last seconds before the sleep timer pauses the book, and the pause
  /// it made, until the listener plays again.
  bool _sleepTimerActs() {
    final sleep = _sleepTimer();
    return switch (sleep.status) {
      SleepTimerStatus.idle => false,
      SleepTimerStatus.running =>
        sleep.counting && sleep.remaining <= sleepFadeDuration,
      SleepTimerStatus.expired => sleep != _wokenFrom,
    };
  }

  Future<void> _begin(ListeningTrigger trigger) {
    if (_run != null) return _last;
    final window = _window();
    if (ListeningPolicy.skip(trigger, _facts(window)) != null) {
      return Future.value();
    }
    final run = _run = _Run(trigger, window!, _text!, _clock.now());
    run.limit = _clock.schedule(_timeLimit, () {
      const answer = ListeningNotAvailable(ListeningProblem.tooSlow);
      run.faults.add(ListeningFault('${run.step} too-slow'));
      _keepAttempt(run, answer);
      _cancel();
      _answer(answer);
    });
    unawaited(_guarded(run));
    return _last = run.done.future;
  }

  Future<void> _guarded(_Run run) async {
    ListeningStatus? answer;
    try {
      answer = await _listen(run);
    } on Object catch (e) {
      // The type only: an error may quote what it was working on.
      _onProblem?.call('Listening failed (${e.runtimeType})');
      final code = e is SqliteException ? ' ${e.extendedResultCode}' : '';
      run.faults.add(ListeningFault('${run.step} ${e.runtimeType}$code'));
      answer = ListeningNotAvailable(switch (run.step) {
        _Step.recognise => ListeningProblem.recognitionFailed,
        _Step.search => ListeningProblem.textUnsearchable,
        _ => ListeningProblem.failed,
      });
    }
    if (!run.over) {
      _end(run);
      _keepAttempt(run, answer);
      if (answer is! ListeningPlaceSure) _rememberAttempt(run);
      if (answer != null) _answer(answer);
    }
    run.done.complete();
  }

  /// The steps of one recognition; null when there is nothing to say (another
  /// chapter is offered). After every wait the run may be over.
  Future<ListeningStatus?> _listen(_Run run) async {
    final window = run.window;
    final text = run.text;
    const over = ListeningIdle();

    final support = await _recogniser.support(text.language);
    if (run.over) return over;
    _noteBlocked(support);
    var skip = ListeningPolicy.skip(
      run.trigger,
      _facts(window, support: support),
    );
    if (skip != null) return _statusOf(run, skip);

    run.step = _Step.estimate;
    final whole = window.origin == AudioChapterOrigin.wholeBook;
    final wholeBookOff = whole && !await _wholeBook.isOn(bookId);
    if (run.over) return over;
    final estimate = await _estimates.estimate(
      bookId: bookId,
      audioChapter: window.audioChapter,
      index: text.index,
      origin: window.origin,
      durationMs: window.chapterMs,
      textChapter: run.textChapter,
    );
    if (run.over) return over;
    final near = await _pointNear(window);
    if (run.over) return over;
    ListeningSkip? skipWith(DeviceLoad? load) => ListeningPolicy.skip(
      run.trigger,
      _facts(
        window,
        support: support,
        wholeBookOff: wholeBookOff,
        hasEstimate: estimate.hasEstimate,
        pointNear: near,
        load: load,
      ),
    );
    skip = skipWith(null);
    if (skip != null) return _statusOf(run, skip);
    final load = await _recogniser.load();
    if (run.over) return over;
    skip = skipWith(load);
    if (skip != null) return _statusOf(run, skip);

    final location = _locationOf(window)!;
    run.step = _Step.recognise;
    final heard = await _recognise(
      run,
      SpeechWindowRequest(
        location: location,
        start: window.fileStart,
        end: window.fileEnd,
        language: text.language,
      ),
    );
    if (run.over) return over;
    final List<RecognisedWord> words;
    switch (heard) {
      case SpeechWindowCancelled():
        return const ListeningNotAvailable(ListeningProblem.recognitionFailed);
      case SpeechWindowFailed(:final reason):
        if (_holdsForFile(reason)) {
          _unsuitableFiles.add(location);
          return const ListeningNotAvailable(ListeningProblem.fileUnsuitable);
        }
        return ListeningNotAvailable(await _problemOf(reason, text.language));
      case SpeechWindowWords(words: final recognised):
        words = recognised;
    }
    run.words = words.length;
    run.confidence = _meanConfidence(words);
    if (words.isEmpty) return const ListeningNotSure(ListeningDoubt.noWords);

    run.step = _Step.search;
    final spoken = HeardWindow(
      words: words,
      startMs: window.startMs,
      endMs: window.positionMs,
    );
    final result = await text.search(spoken, estimate, run.cancelled.future);
    if (run.over) return over;
    if (result is! ListeningFound) return _notFound(run, result);
    final word = result.correctionWordFor(estimate);
    if (word == null || result.outsideMatchedChapter) {
      const unclear = ListeningNotSure(ListeningDoubt.otherChapter);
      if (!_mayBeOffered(window, result)) return unclear;
      // The search stops at the nearest place. Before another chapter is
      // offered, the whole text is read for a second one.
      final again = await text.search(spoken, null, run.cancelled.future);
      if (run.over) return over;
      if (again is! ListeningFound) return _notFound(run, again);
      if (again.chapter != result.chapter) return unclear;
      _suggest(window, result);
      return null;
    }
    run.step = _Step.store;
    return _store(run, estimate, result, word);
  }

  /// Asks the device, and once more when it failed for a reason that can pass.
  Future<SpeechWindowResult> _recognise(
    _Run run,
    SpeechWindowRequest request,
  ) async {
    final first = await _ask(run, request);
    if (run.over || !await _mayPass(first, request.language)) return first;
    if (run.over) return first;
    final load = await _recogniser.load();
    if (run.over || load.lowPower || load.hot) return first;
    return _ask(
      run,
      request.again(
        avoiding: first is SpeechWindowFailed ? first.system : null,
      ),
    );
  }

  Future<SpeechWindowResult> _ask(_Run run, SpeechWindowRequest request) async {
    run.recognising = true;
    final heard = await _recogniser.recognise(request);
    run.recognising = false;
    if (run.over) return heard;
    switch (heard) {
      case SpeechWindowWords(:final system, :final audio):
        run
          ..system = system
          ..audio = audio;
      case SpeechWindowCancelled():
        // Nobody here cancelled it, or the run would be over.
        run.faults.add(ListeningFault('ended-by-the-system'));
      case SpeechWindowFailed(:final reason, :final cause, :final system):
        run
          ..system = system ?? run.system
          ..audio = heard.audio ?? run.audio
          ..faults.add(ListeningFault(cause ?? reason.name, system: system));
        // Names and codes only, so that a failure on a real device can be
        // explained; see [SpeechWindowFailed.cause].
        if (cause != null) _onProblem?.call('Listening: $heard');
    }
    return heard;
  }

  /// Whether the same request can go better a moment later. Not for a file
  /// that cannot be read, is not here or has no sure clock.
  Future<bool> _mayPass(SpeechWindowResult result, String language) async =>
      switch (result) {
        SpeechWindowWords() => false,
        SpeechWindowCancelled() => true,
        SpeechWindowFailed(:final reason) => switch (reason) {
          SpeechWindowFailure.failed => true,
          SpeechWindowFailure.notReady =>
            await _recogniser.support(language) == SpeechSupport.ready,
          SpeechWindowFailure.audioNotOnDevice ||
          SpeechWindowFailure.audioUnreadable ||
          SpeechWindowFailure.otherRecording ||
          SpeechWindowFailure.notStarted ||
          SpeechWindowFailure.clockUncertain => false,
        },
      };

  static double? _meanConfidence(List<RecognisedWord> words) {
    final known = [
      for (final word in words)
        if (word.confidence case final c? when c > 0 && c <= 1) c,
    ];
    if (known.isEmpty) return null;
    return known.reduce((a, b) => a + b) / known.length;
  }

  ListeningStatus _notFound(_Run run, ListeningResult result) {
    switch (result) {
      case ListeningNothing(reason: ListeningNothingReason.notInText):
        return const ListeningNotSure(ListeningDoubt.notInText);
      case ListeningNothing(:final cause):
        run.faults.add(ListeningFault('search ${cause ?? 'text-unreadable'}'));
        return const ListeningNotAvailable(ListeningProblem.textUnsearchable);
      case ListeningUnsure(:final reason, :final agreeing):
        run.agreeing = agreeing;
        return ListeningNotSure(switch (reason) {
          ListeningUnsureReason.tooFewWords => ListeningDoubt.tooFewWords,
          ListeningUnsureReason.severalPlaces => ListeningDoubt.severalPlaces,
          ListeningUnsureReason.tooLittleAgreement =>
            ListeningDoubt.tooLittleAgreement,
        });
      case ListeningFound():
        return const ListeningNotSure(ListeningDoubt.otherChapter);
    }
  }

  /// Keeps how an attempt ended ([answer] is null when another chapter was
  /// offered). One that recognised nothing is worth a line only when something
  /// kept it from that; one that was cancelled does not come here.
  void _keepAttempt(_Run run, ListeningStatus? answer) {
    final log = _attempts;
    if (log == null || !run.hasRecognised && answer is! ListeningNotAvailable) {
      return;
    }
    final at = run.startedAt;
    log.add(
      ListeningAttempt(
        at: at,
        trigger: run.trigger,
        result: switch (answer) {
          null => ListeningAttemptResult.otherChapter,
          ListeningPlaceSure() => ListeningAttemptResult.found,
          ListeningNotSure() => ListeningAttemptResult.notSure,
          _ => ListeningAttemptResult.notAvailable,
        },
        problem: answer is ListeningNotAvailable ? answer.problem : null,
        doubt: answer is ListeningNotSure ? answer.doubt : null,
        window: run.window.duration,
        took: _clock.now().difference(at),
        faults: List.unmodifiable(run.faults),
        system: run.system,
        audio: run.audio,
        words: run.words,
        confidence: run.confidence,
        agreeing: run.agreeing,
      ),
    );
  }

  Future<ListeningStatus> _store(
    _Run run,
    ChapterEstimate estimate,
    ListeningFound hit,
    int word,
  ) async {
    final out = await _heard.add(
      bookId: bookId,
      audioChapter: run.window.audioChapter,
      audioMs: hit.audioMs,
      word: word,
      chapter: estimate.space!,
      durationMs: run.window.chapterMs,
      now: _clock.now(),
    );
    final undo = out.undo;
    if (run.over) {
      if (undo != null) await _heard.undo(undo);
      return const ListeningIdle();
    }
    switch (out.status) {
      case HeardPointStatus.stored:
        return ListeningPlaceSure(pressed: run.pressed, changed: undo != null);
      case HeardPointStatus.contradictsOwn:
        return const ListeningNotAvailable(ListeningProblem.ownPointStays);
      case HeardPointStatus.noText || HeardPointStatus.noEstimate:
        return const ListeningNotAvailable(ListeningProblem.notReady);
    }
  }

  bool _mayBeOffered(ListeningWindow window, ListeningFound hit) {
    final edge = _chapterEdge.inMilliseconds;
    return window.origin != AudioChapterOrigin.wholeBook &&
        hit.confidence >= _clearHit &&
        window.duration >= SpeechWindowRequest.shortestAutomatic &&
        window.startMs >= edge &&
        window.positionMs <= window.chapterMs - edge &&
        !_refused.contains(window.audioChapter);
  }

  void _suggest(ListeningWindow window, ListeningFound hit) {
    _emit(
      ListeningState(
        suggestion: ChapterSuggestion(
          audioChapter: window.audioChapter,
          textChapter: hit.chapter,
          wordOffset: hit.wordOffset,
          audioMs: hit.audioMs,
          chapterMs: window.chapterMs,
        ),
        blocked: _state.blocked,
      ),
    );
  }

  Future<bool> _pointNear(ListeningWindow window) async {
    bool near(TextCorrectionPoint p) =>
        (p.audioMs - window.positionMs).abs() <=
        ListeningPolicy.nearPoint.inMilliseconds;
    return (await _own.pointsFor(bookId, window.audioChapter)).any(near) ||
        (await _heard.pointsFor(bookId, window.audioChapter)).any(near);
  }

  /// Whether [reason] is about the file itself, so that asking again for
  /// another moment of it is no use.
  static bool _holdsForFile(SpeechWindowFailure reason) => switch (reason) {
    SpeechWindowFailure.clockUncertain => true,
    SpeechWindowFailure.audioUnreadable ||
    SpeechWindowFailure.otherRecording ||
    SpeechWindowFailure.notStarted ||
    SpeechWindowFailure.notReady ||
    SpeechWindowFailure.audioNotOnDevice ||
    SpeechWindowFailure.failed => false,
  };

  Future<ListeningProblem> _problemOf(
    SpeechWindowFailure reason,
    String language,
  ) async => switch (reason) {
    SpeechWindowFailure.audioNotOnDevice => ListeningProblem.audioNotOnDevice,
    SpeechWindowFailure.clockUncertain => ListeningProblem.fileUnsuitable,
    SpeechWindowFailure.audioUnreadable => ListeningProblem.audioUnreadable,
    SpeechWindowFailure.notStarted ||
    SpeechWindowFailure.failed => ListeningProblem.recognitionFailed,
    SpeechWindowFailure.otherRecording => ListeningProblem.otherRecording,
    SpeechWindowFailure.notReady =>
      await _problemNow(language) ?? ListeningProblem.recognitionFailed,
  };

  /// What the device says after a recognition it was not ready for.
  Future<ListeningProblem?> _problemNow(String language) async {
    final support = await _recogniser.support(language);
    _noteBlocked(support);
    return _problemOfSupport(support);
  }

  static ListeningProblem? _problemOfSupport(SpeechSupport support) =>
      switch (support) {
        SpeechSupport.ready => null,
        SpeechSupport.needsDownload => ListeningProblem.needsDownload,
        SpeechSupport.needsPermission => ListeningProblem.needsPermission,
        SpeechSupport.permissionRefused => ListeningProblem.permissionRefused,
        SpeechSupport.languageUnsupported =>
          ListeningProblem.languageUnsupported,
        SpeechSupport.deviceUnsupported => ListeningProblem.deviceUnsupported,
        SpeechSupport.microphoneRisk => ListeningProblem.microphoneRisk,
      };

  /// Ends the running recognition and the wait after play or pause. With
  /// [tried] its seconds are not tried again.
  void _cancel({bool tried = true}) {
    _pressTimer?.cancel();
    _pressTimer = null;
    final run = _run;
    if (run == null) return;
    _end(run);
    run.cancelled.complete();
    if (tried) _rememberAttempt(run);
    if (run.recognising) {
      unawaited(
        _recogniser.cancel().catchError(
          (Object e) =>
              _onProblem?.call('Cancelling failed (${e.runtimeType})'),
        ),
      );
    }
  }

  void _end(_Run run) {
    run
      ..over = true
      ..limit?.cancel();
    _run = null;
  }

  void _rememberAttempt(_Run run) {
    if (!run.hasRecognised) return;
    _tried = (chapter: run.window.audioChapter, ms: run.window.positionMs);
  }

  // ------------------------------------------------------------------ answers

  ListeningStatus _statusOf(_Run run, ListeningSkip skip) => switch (skip) {
    ListeningSkip.pointNear => ListeningPlaceSure(
      pressed: run.pressed,
      changed: false,
    ),
    ListeningSkip.tooLittleAudio => const ListeningNotSure(
      ListeningDoubt.tooLittleAudio,
    ),
    ListeningSkip.audioNotOnDevice => const ListeningNotAvailable(
      ListeningProblem.audioNotOnDevice,
    ),
    ListeningSkip.fileUnsuitable => const ListeningNotAvailable(
      ListeningProblem.fileUnsuitable,
    ),
    ListeningSkip.wholeBookOff => const ListeningNotAvailable(
      ListeningProblem.wholeBookOff,
    ),
    ListeningSkip.deviceUnsupported => const ListeningNotAvailable(
      ListeningProblem.deviceUnsupported,
    ),
    ListeningSkip.languageUnsupported => const ListeningNotAvailable(
      ListeningProblem.languageUnsupported,
    ),
    ListeningSkip.needsDownload => const ListeningNotAvailable(
      ListeningProblem.needsDownload,
    ),
    ListeningSkip.needsPermission => const ListeningNotAvailable(
      ListeningProblem.needsPermission,
    ),
    ListeningSkip.permissionRefused => const ListeningNotAvailable(
      ListeningProblem.permissionRefused,
    ),
    ListeningSkip.microphoneRisk => const ListeningNotAvailable(
      ListeningProblem.microphoneRisk,
    ),
    // Left out on purpose: nothing to say.
    ListeningSkip.switchedOff ||
    ListeningSkip.inBackground ||
    ListeningSkip.textHidden ||
    ListeningSkip.noAudio ||
    ListeningSkip.noText ||
    ListeningSkip.pressedAgain ||
    ListeningSkip.sleepTimer ||
    ListeningSkip.alreadyTried ||
    ListeningSkip.noEstimate ||
    ListeningSkip.lowPower ||
    ListeningSkip.hot => const ListeningIdle(),
  };

  void _answer(ListeningStatus status) => _emit(
    ListeningState(
      status: status,
      suggestion: _state.suggestion,
      blocked: _state.blocked,
    ),
  );

  void _noteBlocked(SpeechSupport support) {
    final blocked = _problemOfSupport(support);
    if (blocked == _state.blocked) return;
    _emit(
      ListeningState(
        status: _state.status,
        suggestion: _state.suggestion,
        blocked: blocked,
      ),
    );
  }

  void _emit(ListeningState next) {
    if (_disposed) return;
    if (next.status is ListeningIdle &&
        next.suggestion == null &&
        next.blocked == null &&
        _state.status is ListeningIdle &&
        _state.suggestion == null &&
        _state.blocked == null) {
      return;
    }
    _state = next;
    _states.add(next);
  }
}

/// What a run is doing; the names stand before a technical cause.
enum _Step {
  support,
  estimate,
  recognise,
  search,
  store;

  @override
  String toString() => name;
}

/// One recognition from its trigger to its end.
final class _Run {
  _Run(this.trigger, this.window, this.text, this.startedAt)
    : textChapter = window.origin == AudioChapterOrigin.wholeBook
          ? null
          : text.matches.textFor(window.audioChapter);

  final ListeningTrigger trigger;
  final ListeningWindow window;
  final ListeningText text;
  final DateTime startedAt;

  // For the list of last attempts: never a word that was heard.
  _Step step = _Step.support;
  final List<ListeningFault> faults = [];
  String? system;
  SpeechAudioFacts? audio;
  int? words;
  double? confidence;
  int? agreeing;

  /// The text chapter the audio chapter was matched to at the start.
  final int? textChapter;

  /// Whether play or pause was pressed for it, or while it ran.
  late bool pressed = trigger != ListeningTrigger.textOpened;

  final Completer<void> done = Completer();
  final Completer<void> cancelled = Completer();
  Timer? limit;
  bool recognising = false;
  bool over = false;

  /// Whether it got as far as asking for a recognition.
  bool get hasRecognised => step.index >= _Step.recognise.index;

  /// Whether a place found for [text] is still one for [now].
  bool fits(ListeningText? now) =>
      now != null &&
      now.textId == text.textId &&
      identical(now.index, text.index) &&
      (window.origin == AudioChapterOrigin.wholeBook ||
          now.matches.textFor(window.audioChapter) == textChapter);
}
