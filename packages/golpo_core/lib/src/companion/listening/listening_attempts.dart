/// The last attempts to find a place by listening (change locate-by-listening,
/// requirement "A failure of listening can be explained"): why it worked for
/// one book and not for another, told without the book.
///
/// An attempt has times, counts, names of formats and technical causes. It
/// never has a recognised word, a title, a chapter, a file name, a path or an
/// id: there is no field for one, and a cause that does not have the form of
/// [technicalCause] is dropped. The attempts are kept in memory only, so no
/// table and no backup has them, and they end with the app or the switch.
library;

import 'dart:async';

import 'listening_policy.dart' show ListeningTrigger;
import 'listening_state.dart';
import 'speech_window_recogniser.dart';

/// What came of an attempt.
enum ListeningAttemptResult {
  /// The place was found and stored.
  found,

  /// The words are clearly in another chapter, which was suggested.
  otherChapter,

  /// See [ListeningNotSure].
  notSure,

  /// See [ListeningNotAvailable].
  notAvailable,
}

/// A step that went wrong; the attempt may have gone on after it.
final class ListeningFault {
  /// [cause] and [system] are kept only in the form of [technicalCause].
  ListeningFault(String cause, {String? system})
    : cause = technicalCause(cause)!,
      system = technicalCause(system);

  /// Names and numbers, such as `open-audio 1685348671`.
  final String cause;

  /// The system's recogniser it happened with, when known.
  final String? system;

  @override
  String toString() => system == null ? cause : '$cause ($system)';
}

/// One attempt: something was recognised, or a [ListeningProblem] kept it from
/// that. What Golpo leaves out to save work is none.
final class ListeningAttempt {
  /// An attempt.
  ListeningAttempt({
    required this.at,
    required this.trigger,
    required this.result,
    required this.window,
    required this.took,
    this.problem,
    this.doubt,
    this.faults = const [],
    String? system,
    this.audio,
    this.words,
    this.confidence,
    this.agreeing,
  }) : system = technicalCause(system);

  /// When it began.
  final DateTime at;

  /// What asked for it.
  final ListeningTrigger trigger;

  /// How it ended.
  final ListeningAttemptResult result;

  /// How many seconds before the position were wanted.
  final Duration window;

  /// How long it took.
  final Duration took;

  /// Why, for [ListeningAttemptResult.notAvailable].
  final ListeningProblem? problem;

  /// Why, for [ListeningAttemptResult.notSure].
  final ListeningDoubt? doubt;

  /// What went wrong, in order: two after a second try that failed too, one
  /// also when the second try worked.
  final List<ListeningFault> faults;

  /// The system's recogniser that was used last, when known.
  final String? system;

  /// What kind of audio it was, as far as the file was read.
  final SpeechAudioFacts? audio;

  /// How many words were recognised; null when no recognition ended.
  final int? words;

  /// How sure the recogniser was of its words on average, from 0 to 1.
  final double? confidence;

  /// How many of the words agree with the text at the best place.
  final int? agreeing;
}

/// The newest [limit] attempts of this start of the app, newest first.
final class ListeningAttemptLog {
  /// An empty log.
  ListeningAttemptLog();

  /// More are not kept.
  static const limit = 20;

  final List<ListeningAttempt> _attempts = [];
  final StreamController<List<ListeningAttempt>> _changes =
      StreamController.broadcast();

  /// The attempts, newest first.
  List<ListeningAttempt> get attempts => List.unmodifiable(_attempts);

  /// [attempts] after each change.
  Stream<List<ListeningAttempt>> get changes => _changes.stream;

  /// Keeps [attempt], and drops the oldest beyond [limit].
  void add(ListeningAttempt attempt) {
    _attempts.insert(0, attempt);
    if (_attempts.length > limit) _attempts.removeLast();
    _changes.add(attempts);
  }

  /// Forgets all: the switch was turned off.
  void clear() {
    _attempts.clear();
    _changes.add(attempts);
  }
}
