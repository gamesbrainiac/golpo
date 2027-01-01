/// Reads a summary aloud with a voice of the device (add-book-summaries design
/// D10). The book pauses first, and goes on afterwards only if it was playing.
/// Nothing here holds or logs the text longer than it is read.
library;

import 'dart:async';

import '../../playback/audio_session.dart';
import '../../playback/playback_engine.dart';
import '../../playback/playback_state.dart';

/// How the voice ended.
enum VoiceOutcome {
  /// Everything was read.
  finished,

  /// [SystemVoice.stop], another text, or the system ended it.
  stopped,

  /// The device has no voice for the language that works offline.
  noVoice,

  /// The voice of the device did not work.
  failed,
}

/// The voice of the system. It neither pauses the book nor asks for the sound.
abstract interface class SystemVoice {
  /// Reads [pieces] (see [speechPieces]) in [language] (BCP 47), and completes
  /// when that is over. Ends the text before it as [VoiceOutcome.stopped].
  /// Never throws.
  Future<VoiceOutcome> speak(List<String> pieces, {required String language});

  /// Ends the reading at once. Never throws.
  Future<void> stop();
}

/// Why nothing is read.
enum ReadAloudProblem {
  /// The device has no voice for the language that works offline.
  noVoice,

  /// The system gives Golpo no sound now, for example during a call.
  noSound,

  /// The voice of the device did not work.
  failed,
}

final class _Run {
  _Run(this.bookId, {required this.resumes});

  final String? bookId;

  /// Whether the book goes on after it.
  bool resumes;

  /// Whether the book is paused, so that playing it is the user's wish.
  bool isArmed = false;

  final Completer<void> _over = Completer();
  bool get isOver => _over.isCompleted;
  Future<void> get over => _over.future;
  void end() {
    if (!isOver) _over.complete();
  }
}

/// See the library comment. What ends a reading, and what the book does then
/// if it was playing before:
///
/// | Ends it | The book |
/// |---|---|
/// | the end of the text, [stop], a problem | goes on |
/// | a call, an alarm | goes on when that is over, if the system allows it |
/// | another app takes the sound for good (not while mixing), headphones gone | stays paused |
/// | [silence]: a pause from a headset, a car or the lock screen | stays paused |
/// | the user plays the book, or opens another one | is the user's |
///
/// Another text read in between takes over whether the book goes on. While a call
/// lasts the book never goes on by itself, whatever ends a reading.
final class ReadAloud {
  /// [mixesWithOthers] tells whether the sound of other apps is mixed with the
  /// book; then another app that starts to play does not end the reading.
  ReadAloud({
    required this.engine,
    required this.voice,
    this.session,
    this.mixesWithOthers,
  }) {
    _states = engine.states.listen((_) => _onBook());
    _events = session?.events.listen(_onSound);
  }

  /// The book.
  final PlaybackEngine engine;

  /// The voice.
  final SystemVoice voice;

  /// The audio session shared with the book; null where there is none.
  final AudioSessionPort? session;

  /// See the constructor.
  final bool Function()? mixesWithOthers;

  late final StreamSubscription<PlaybackState> _states;
  late final StreamSubscription<AudioSessionEvent>? _events;

  _Run? _run;

  /// The book that goes on when a call is over.
  String? _afterCall;

  /// Whether a call or an alarm has the sound. iOS does not always say when it
  /// is over; the book playing again says so too.
  bool _isInterrupted = false;
  bool _wasPlaying = false;

  /// The book that is about to go on.
  String? _goingOn;
  Future<void>? _pausing;
  Future<void>? _resuming;
  bool _isDisposed = false;

  /// Whether a text is being read.
  bool get isReading => _run != null;

  /// Reads [text] in [language] (BCP 47) and completes when that is over: with
  /// null when it was read or stopped, else with why not.
  Future<ReadAloudProblem?> read(
    String text, {
    required String language,
  }) async {
    if (_isDisposed) return null;
    final before = _run;
    final bookId = engine.state.bookId;
    final run = _run = _Run(
      bookId,
      resumes:
          (before?.resumes ?? false) ||
          (bookId != null && bookId == _afterCall),
    );
    _afterCall = null;
    if (before != null) {
      before.end();
      unawaited(voice.stop());
    }
    if (_resuming case final resuming?) await resuming;
    if (run.isOver) return null;
    if (engine.state.isPlaying) {
      run.resumes = true;
      final pausing = _pausing = engine.pause();
      await pausing;
      _pausing = null;
      if (run.isOver) return null;
    }
    run.isArmed = true;
    _onBook();
    if (run.isOver) return null;
    if (!(await session?.activate() ?? true)) {
      if (run.isOver) return null;
      _finish(run);
      return ReadAloudProblem.noSound;
    }
    if (run.isOver) return null;
    final outcome = await Future.any<VoiceOutcome?>([
      voice.speak(speechPieces(text), language: language),
      run.over.then((_) => null),
    ]);
    if (run.isOver) return null;
    _finish(run);
    return switch (outcome) {
      VoiceOutcome.noVoice => ReadAloudProblem.noVoice,
      VoiceOutcome.failed => ReadAloudProblem.failed,
      _ => null,
    };
  }

  /// Ends the reading; the book goes on if it was playing before.
  Future<void> stop() async {
    final run = _run;
    if (run == null) return;
    _silence(run);
    _finish(run);
    await _resuming;
  }

  /// The user wants silence: ends the reading, and the book stays paused, also
  /// after a call. Tells whether a text was being read.
  bool silence() {
    _afterCall = null;
    _goingOn = null;
    final run = _run;
    if (run == null) return false;
    _silence(run);
    return true;
  }

  /// Ends the reading and leaves the book alone.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    if (_run case final run?) _silence(run);
    _afterCall = null;
    await _states.cancel();
    await _events?.cancel();
  }

  void _silence(_Run run) {
    _run = null;
    run.end();
    unawaited(voice.stop());
  }

  void _finish(_Run run) {
    if (identical(_run, run)) _run = null;
    run.end();
    if (run.resumes) _resume(run.bookId);
  }

  void _resume(String? bookId) {
    if (bookId == null) return;
    _goingOn = bookId;
    final resuming = _resuming = _goOn(bookId);
    unawaited(
      resuming.whenComplete(() {
        if (identical(_resuming, resuming)) _resuming = null;
      }),
    );
  }

  Future<void> _goOn(String bookId) async {
    if (_pausing case final pausing?) await pausing;
    if (_goingOn != bookId) return;
    _goingOn = null;
    final state = engine.state;
    if (_isInterrupted) {
      if (state.bookId == bookId && !state.isPlaying) _afterCall = bookId;
      return;
    }
    // Paused: not at its end, not failed, and not already playing.
    if (state.bookId == bookId && state.status == PlaybackStatus.paused) {
      await engine.play();
    }
  }

  /// Looks at the state of now: the stream may still bring one from before the
  /// pause.
  void _onBook() {
    final state = engine.state;
    if (state.isPlaying && !_wasPlaying) _isInterrupted = false;
    _wasPlaying = state.isPlaying;
    if (_afterCall != null && (state.isPlaying || state.bookId != _afterCall)) {
      _afterCall = null;
    }
    final run = _run;
    if (run != null &&
        (state.bookId != run.bookId || run.isArmed && state.isPlaying)) {
      _silence(run);
    }
  }

  void _onSound(AudioSessionEvent event) {
    final run = _run;
    switch (event) {
      case InterruptionBegan(kind: InterruptionKind.pause):
        _isInterrupted = true;
        _wasPlaying = engine.state.isPlaying;
        if (run == null) return;
        _silence(run);
        if (run.resumes) _afterCall = run.bookId;
      case InterruptionBegan(kind: InterruptionKind.unknown):
        _isInterrupted = false;
        if (mixesWithOthers?.call() ?? false) return;
        _afterCall = null;
        if (run != null) _silence(run);
      case BecomingNoisy():
        _afterCall = null;
        _goingOn = null;
        if (run != null) _silence(run);
      case InterruptionBegan(kind: InterruptionKind.duck) ||
          InterruptionEnded(kind: InterruptionKind.duck):
        break;
      case InterruptionEnded(:final shouldResume):
        _isInterrupted = false;
        final book = _afterCall;
        _afterCall = null;
        if (shouldResume) _resume(book);
    }
  }
}

/// [tag], the language that a text gives itself, as BCP 47 ("en_US" is
/// "en-US"); null when it says nothing ("und") or is no tag.
String? speechLanguage(String? tag) {
  final parts = tag?.trim().replaceAll('_', '-').split('-') ?? const [''];
  final language = parts.first.toLowerCase();
  if (!RegExp(r'^[a-z]{2,3}$').hasMatch(language) ||
      const {'und', 'mul', 'zxx', 'mis'}.contains(language) ||
      !parts.skip(1).every(RegExp(r'^[A-Za-z0-9]{1,8}$').hasMatch)) {
    return null;
  }
  return [language, ...parts.skip(1)].join('-');
}

/// No piece is longer, in UTF-16 units. Android refuses more than 4,000 at
/// once (`TextToSpeech.getMaxSpeechInputLength`), and an engine may take less
/// well to long ones.
const int speechPieceLimit = 1000;

final _sentenceEnd = RegExp('[.!?…]["\'”’»)\\]]*\\s|[。！？]["”’」』）]*');

/// [text] in the pieces in which a voice reads it: its paragraphs, and one
/// longer than [limit] cut after a sentence, else between words, else anywhere
/// but inside a character.
List<String> speechPieces(String text, {int limit = speechPieceLimit}) {
  final pieces = <String>[];
  for (final paragraph in text.split(RegExp(r'\n\s*\n'))) {
    var rest = paragraph.replaceAll(RegExp(r'\s+'), ' ').trim();
    while (rest.length > limit) {
      final head = rest.substring(0, limit + 1);
      var cut = 0;
      for (final end in _sentenceEnd.allMatches(head)) {
        // One more than the limit may be the space after the sentence.
        if (end.end <= limit || head.endsWith(' ')) cut = end.end;
      }
      if (cut == 0) cut = head.lastIndexOf(' ');
      if (cut <= 0) {
        cut = limit;
        final unit = rest.codeUnitAt(cut);
        if (unit >= 0xDC00 && unit <= 0xDFFF && cut > 1) cut--;
      }
      final piece = rest.substring(0, cut).trim();
      if (piece.isNotEmpty) pieces.add(piece);
      rest = rest.substring(cut).trim();
    }
    if (rest.isNotEmpty) pieces.add(rest);
  }
  return pieces;
}
