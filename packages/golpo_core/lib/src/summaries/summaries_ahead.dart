/// Summaries of finished chapters ahead of time (add-book-summaries design D11
/// and D14).
///
/// - Everything is made by the one [SummaryService], so its check of the
///   consent, its reuse and its turns hold here too. Nothing here asks the
///   user anything: without a consent or a model there is no summary.
/// - One chapter at a time. Before each one it is looked at again whether the
///   user is waiting for a summary, and before every request whether the work
///   is allowed.
/// - After a failure there is a pause that doubles, up to [longestPause].
///   Nothing but a changed server or the switch ends it early.
/// - A request that was lost because the charger or the network went, or that
///   was cut off when the user left the app, is no failure of the server.
/// - No chapter is tried more than [mostTries] times for one text, whatever
///   came of it, until the app starts again or the server changes. In the
///   background the last try is kept: when the server was off all night, every
///   chapter still has one when the user comes back.
///
/// Nothing here logs.
library;

import 'package:drift/drift.dart';

import '../../library/db/library_database.dart';
import '../../playback/clock.dart';
import '../companion/matching/matter.dart' show MatterPlacement;
import 'ai_server_failure.dart';
import 'heard_plan.dart';
import 'heard_text.dart';
import 'summary_outcome.dart';
import 'summary_service.dart';
import 'summary_store.dart';

/// A book that has a text and that the user has started and not finished.
final class StartedBook {
  /// Creates it.
  const StartedBook({
    required this.id,
    required this.textId,
    required this.mark,
  });

  /// The id of the book.
  final String id;

  /// The id of its text.
  final String textId;

  /// Another one after the user has listened on, or with another text.
  final String mark;
}

/// The [StartedBook]s of the library, the one played last first.
Future<List<StartedBook>> startedBooks(LibraryDatabase db) async {
  final texts = db.companionTexts;
  final progress = db.progress;
  final rows =
      await (db.select(progress).join([
              innerJoin(texts, texts.bookId.equalsExp(progress.bookId)),
            ])
            ..where(
              progress.lastPlayedAt.isNotNull() &
                  progress.finished.equals(false),
            )
            ..orderBy([
              OrderingTerm.desc(progress.lastPlayedAt),
              OrderingTerm.asc(progress.bookId),
            ]))
          .get();
  return [
    for (final row in rows)
      if ((row.readTable(progress), row.readTable(texts).id) case (
        final p,
        final textId,
      ))
        StartedBook(
          id: p.bookId,
          textId: textId,
          mark:
              '$textId ${p.positionMs} '
              '${p.lastPlayedAt?.millisecondsSinceEpoch}',
        ),
  ];
}

/// Calls `gone` when the text of the book is no longer `textId`; the result
/// ends that.
typedef WatchText = void Function() Function(
  String bookId,
  String textId,
  void Function() gone,
);

/// The chapter that is being summarised.
typedef _Now = ({String bookId, int textChapter, SummaryJob job});

/// See the library comment.
final class SummariesAhead {
  /// Creates it, switched off.
  ///
  /// [mayWork] says whether the device charges on an unmetered network and a
  /// request can be made without a question to the user. [isUserWaiting] says
  /// whether a summary that the user asked for is being made. [onMade] is told
  /// the book after each new summary.
  SummariesAhead({
    required this._service,
    required this._heardText,
    required this._books,
    required this._mayWork,
    required this._isUserWaiting,
    required this._clock,
    required this._watchText,
    this._onMade,
  });

  /// The pause after the first failure.
  static const firstPause = Duration(minutes: 15);

  /// The longest pause between two failures.
  static const longestPause = Duration(hours: 6);

  /// How often a chapter is tried.
  static const mostTries = 3;

  final Future<SummaryService> Function() _service;
  final Future<HeardText?> Function(String bookId) _heardText;
  final Future<List<StartedBook>> Function() _books;
  final Future<bool> Function() _mayWork;
  final bool Function() _isUserWaiting;
  final Clock _clock;
  final WatchText _watchText;
  final void Function(String bookId)? _onMade;

  var _isOn = false;
  var _isLooking = false;
  var _lookAgain = false;
  _Now? _now;

  /// How many failures came one after the other.
  var _failures = 0;
  DateTime? _pausedUntil;

  /// Whether the app is in the background, and whether it was there at some
  /// time since the running request began.
  var _isAway = false;
  var _wasAway = false;

  /// The chapter whose request was running when the app was left.
  (String, int)? _running;
  (String, int)? _cutOff;

  /// [_failures] and [_pausedUntil] as they were before the first failure in
  /// the background; null when there was none.
  (int, DateTime?)? _beforeAway;

  /// By text and chapter.
  final _tries = <(String, int), int>{};

  /// The mark with which there was nothing left to do for a book.
  final _settled = <String, String>{};

  /// Starts to work, now and whenever [look] is called.
  Future<void> switchOn() {
    if (_isOn) return look();
    _isOn = true;
    return startAfresh();
  }

  /// Ends the work after the request that is running. What is stored stays.
  void switchOff() => _isOn = false;

  /// Ends the request that is running too: the app closes.
  void close() {
    switchOff();
    _now?.job.stop();
  }

  /// Forgets what failed, and looks: the server has changed.
  Future<void> startAfresh() {
    _failures = 0;
    _pausedUntil = null;
    _beforeAway = null;
    _tries.clear();
    return look(everywhere: true);
  }

  /// The app is no longer on the screen. The system may cut a request off now
  /// or stop the app, so a failure from here on says little about the server.
  void leave() {
    if (_isAway) return;
    _isAway = _wasAway = true;
    _cutOff = _running;
  }

  /// The app is on the screen again, and looks. The pause after failures in
  /// the background is over, and the one request that leaving the app cut off
  /// is not counted. Any other try in the background is.
  Future<void> comeBack() {
    _isAway = false;
    if (_cutOff case final key?) {
      _giveBack(key);
      _cutOff = null;
    }
    if (_beforeAway case (final failures, final until)) {
      _failures = failures;
      _pausedUntil = until;
      _beforeAway = null;
    }
    return look(everywhere: true);
  }

  /// Summarises the finished chapters that have no summary, as long as that is
  /// allowed. Call it when something may have changed; it does nothing when it
  /// is at work already, switched off or in a pause after a failure. Books
  /// that had nothing left to do and were not played since are looked at only
  /// with [everywhere].
  Future<void> look({bool everywhere = false}) async {
    if (everywhere) _settled.clear();
    _lookAgain = true;
    if (_isLooking) return;
    _isLooking = true;
    try {
      while (_lookAgain) {
        _lookAgain = false;
        while (await _makeOne()) {}
      }
    } on Object {
      // The library could not be read. The cause is not given, because its
      // text could quote the book.
      _pause();
    } finally {
      _isLooking = false;
    }
  }

  /// The user asked for [subject] of [bookId], which goes first: the running
  /// request is stopped, unless it makes the very chapter that is needed.
  void makeWayFor(String bookId, SummarySubject subject) {
    final now = _now;
    if (now == null) return;
    final isNeeded =
        now.bookId == bookId &&
        (subject.kind == SummaryKind.storySoFar ||
            subject == SummarySubject.chapter(now.textChapter));
    if (!isNeeded) now.job.stop();
  }

  bool get _isPaused {
    final until = _pausedUntil;
    if (until == null) return false;
    final left = until.difference(_clock.now());
    // More than the longest pause: the clock of the device was set back.
    return left > Duration.zero && left <= longestPause;
  }

  void _pause() {
    var pause = firstPause;
    for (var i = 0; i < _failures && pause < longestPause; i++) {
      pause *= 2;
    }
    _failures++;
    _pausedUntil = _clock.now().add(
      pause < longestPause ? pause : longestPause,
    );
  }

  bool get _isFree => _isOn && !_isUserWaiting() && !_isPaused;

  /// Makes one summary. False when there is no more to do for now.
  Future<bool> _makeOne() async {
    if (!_isFree || !await _mayWork()) return false;
    final next = await _next();
    if (next == null) return false;
    final (book, textChapter) = next;
    final service = await _service();
    // Finding it took a while.
    if (!await _mayWork() || !_isFree) return false;

    final key = (book.textId, textChapter);
    _tries.update(key, (n) => n + 1, ifAbsent: () => 1);
    _wasAway = _isAway;
    _running = key;
    final outcome = await _make(service, book, textChapter);
    switch (outcome) {
      case SummaryReady():
        if (_cutOff == key) _cutOff = null;
        _failures = 0;
        _beforeAway = null;
        _onMade?.call(book.id);
        return true;
      case SummaryStopped() || SummaryNeedsConsent():
        _takeBack(key);
        return false;
      case SummaryServerFailed(:final failure) when _mayBeCutOff(failure):
        if (!await _isStillAllowed()) {
          _takeBack(key);
        } else if (_isAway) {
          // The server may be off for the whole night.
          _beforeAway ??= (_failures, _pausedUntil);
          _pause();
        } else if (_wasAway) {
          // It came back meanwhile, and [comeBack] has seen to the try.
          _lookAgain = true;
        } else {
          _pause();
        }
        return false;
      default:
        // An answer of the server: nothing was cut off.
        if (_cutOff == key) _cutOff = null;
        _pause();
        return false;
    }
  }

  void _giveBack((String, int) key) =>
      _tries.update(key, (n) => n > 0 ? n - 1 : 0, ifAbsent: () => 0);

  /// For a request that says nothing about the chapter.
  void _takeBack((String, int) key) {
    _giveBack(key);
    if (_cutOff == key) _cutOff = null;
  }

  /// Whether [failure] is what a lost connection looks like. Anything else is
  /// an answer of the server.
  static bool _mayBeCutOff(AiServerFailure failure) => switch (failure) {
    AiServerFailure.cannotConnect ||
    AiServerFailure.notFound ||
    AiServerFailure.timeout ||
    AiServerFailure.localNetworkRefused => true,
    _ => false,
  };

  Future<SummaryOutcome> _make(
    SummaryService service,
    StartedBook book,
    int textChapter,
  ) async {
    final job = service.summarise(
      book.id,
      SummarySubject.chapter(textChapter),
      mayAsk: _isStillAllowed,
    );
    _now = (bookId: book.id, textChapter: textChapter, job: job);
    final unwatch = _watchText(book.id, book.textId, job.stop);
    try {
      return await job.outcome;
    } finally {
      _now = null;
      _running = null;
      unwatch();
    }
  }

  Future<bool> _isStillAllowed() async {
    try {
      // The switch is looked at last: the rest takes a moment.
      return await _mayWork() && _isOn;
    } on Object {
      return false;
    }
  }

  /// The next chapter: of the book played last, in the order of the book; one
  /// that was tried before only when there is no other.
  Future<(StartedBook, int)?> _next() async {
    (StartedBook, int)? later;
    final limit = _isAway ? mostTries - 1 : mostTries;
    var leastTries = limit;
    for (final book in await _books()) {
      if (_settled[book.id] == book.mark) continue;
      if (!_isFree) return null;
      final missing = await _missing(book.id);
      if (missing == null) continue;
      var isSettled = true;
      for (final textChapter in missing) {
        final tries = _tries[(book.textId, textChapter)] ?? 0;
        if (tries == 0) return (book, textChapter);
        if (tries < limit) isSettled = false;
        if (tries < leastTries) {
          leastTries = tries;
          later = (book, textChapter);
        }
      }
      if (isSettled) _settled[book.id] = book.mark;
    }
    return later;
  }

  /// The finished chapters of which the story so far needs a summary and has
  /// none; null when nothing can be said about the book, for example because
  /// the user has not answered yet whether they heard what lies before.
  Future<List<int>?> _missing(String bookId) async {
    final state = await (await _service()).recap(bookId);
    if (state is! RecapReady) return null;
    final open = [
      for (final section in storySections(state.chapters))
        if (section.complete &&
            state.summaryOf(SummarySubject.chapter(section.textChapter)) ==
                null)
          section,
    ];
    if (open.isEmpty) return const [];
    final text = await _heardText(bookId);
    if (text == null) return null;
    return [
      for (final section in open)
        if (text.wordsOf(section) >= shortChapterWords) section.textChapter,
    ];
  }
}

/// The part of [heard] that tells the story: without a preface or a licence
/// that was read out, unless there is nothing else.
List<HeardSection> storySections(List<HeardSection> heard) {
  final body = [
    for (final section in heard)
      if (section.matter == MatterPlacement.body) section,
  ];
  return body.isEmpty ? heard : body;
}
