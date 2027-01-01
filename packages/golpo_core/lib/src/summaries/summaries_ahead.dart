/// Summaries of finished chapters ahead of time (add-book-summaries design D11
/// and D14).
///
/// - Everything is made by the one [SummaryService], so its check of the
///   consent, its reuse and its turns hold here too. Nothing here asks the
///   user anything: without a consent or a model there is no summary.
/// - One chapter at a time. Before each one it is looked at again whether the
///   user is waiting for a summary, and before every request whether the work
///   is allowed.
/// - The names of a chapter (D20) come after the summaries of the book, by the
///   same rules. They have tries of their own, and a failure of theirs pauses
///   only the names: no summary waits for them, and a chapter without names is
///   not one without a summary.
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

/// What is made for a chapter: its summary or its names.
typedef _Task = ({StartedBook book, int textChapter, bool isNames});

/// Which one it is, for one text.
typedef _Key = (String textId, int textChapter, bool isNames);

_Key _keyOf(_Task task) => (task.book.textId, task.textChapter, task.isNames);

/// One try of a [_Task].
final class _Try {
  _Try(this.task);

  final _Task task;
  void Function()? stop;

  /// Whether it was taken off the count: once is enough, however often the user
  /// leaves and comes back while it runs.
  bool isGivenBack = false;

  _Key get key => _keyOf(task);
}

/// The pause after failures, which doubles with each one after the other.
final class _Pause {
  _Pause(this._clock);

  final Clock _clock;

  /// How many failures came one after the other.
  var _failures = 0;
  DateTime? _until;

  /// Both as they were before the first failure in the background; null when
  /// there was none.
  (int, DateTime?)? _beforeAway;

  bool get isOn {
    final until = _until;
    if (until == null) return false;
    final left = until.difference(_clock.now());
    // More than the longest pause: the clock of the device was set back.
    return left > Duration.zero && left <= SummariesAhead.longestPause;
  }

  void begin({bool isAway = false}) {
    if (isAway) _beforeAway ??= (_failures, _until);
    const longest = SummariesAhead.longestPause;
    var pause = SummariesAhead.firstPause;
    for (var i = 0; i < _failures && pause < longest; i++) {
      pause *= 2;
    }
    _failures++;
    _until = _clock.now().add(pause < longest ? pause : longest);
  }

  /// The server has answered well.
  void succeed() {
    _failures = 0;
    _beforeAway = null;
  }

  /// The app is on the screen again.
  void comeBack() {
    if (_beforeAway case (final failures, final until)) {
      _failures = failures;
      _until = until;
      _beforeAway = null;
    }
  }

  void clear() {
    succeed();
    _until = null;
  }
}

/// See the library comment.
final class SummariesAhead {
  /// Creates it, switched off.
  ///
  /// [mayWork] says whether the device charges on an unmetered network and a
  /// request can be made without a question to the user. [isUserWaiting] says
  /// whether a summary that the user asked for is being made. [onMade] is told
  /// the book after each new summary and each chapter whose names were found.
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

  /// After a summary that failed, for everything; after names, for names.
  late final _pause = _Pause(_clock);
  late final _namesPause = _Pause(_clock);

  /// Whether the app is in the background, and whether it was there at some
  /// time since the running request began.
  var _isAway = false;
  var _wasAway = false;

  _Try? _running;

  /// The one that was running when the app was left.
  _Try? _cutOff;

  final _tries = <_Key, int>{};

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
    _running?.stop?.call();
  }

  /// Forgets what failed, and looks: the server has changed.
  Future<void> startAfresh() {
    _pause.clear();
    _namesPause.clear();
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
    if (_cutOff case final cutOff?) {
      _giveBack(cutOff);
      _cutOff = null;
    }
    _pause.comeBack();
    _namesPause.comeBack();
    return look(everywhere: true);
  }

  /// Summarises the finished chapters that have no summary, and finds the names
  /// of those whose names are missing, as long as that is allowed. Call it when something may have changed; it does nothing when it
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
      _pause.begin();
    } finally {
      _isLooking = false;
    }
  }

  /// The user asked for [subject] of [bookId], which goes first: the running
  /// request is stopped, unless it makes the very chapter that is needed.
  void makeWayFor(String bookId, SummarySubject subject) {
    final now = _running;
    if (now == null) return;
    final isNeeded =
        !now.task.isNames &&
        now.task.book.id == bookId &&
        (subject.kind == SummaryKind.storySoFar ||
            subject == SummarySubject.chapter(now.task.textChapter));
    if (!isNeeded) now.stop?.call();
  }

  bool get _isFree => _isOn && !_isUserWaiting() && !_pause.isOn;

  /// Makes one summary, or finds the names of one chapter. False when there is
  /// no more to do for now.
  Future<bool> _makeOne() async {
    if (!_isFree || !await _mayWork()) return false;
    final task = await _next();
    if (task == null) return false;
    final service = await _service();
    // Finding it took a while.
    if (!await _mayWork() || !_isFree) return false;

    final now = _Try(task);
    _tries.update(now.key, (n) => n + 1, ifAbsent: () => 1);
    _wasAway = _isAway;
    _running = now;
    final why = await _make(service, now);
    final pause = task.isNames ? _namesPause : _pause;
    switch (why) {
      case null:
        _wasNotCutOff(now);
        pause.succeed();
        _onMade?.call(task.book.id);
        return true;
      case SummaryStopped() || SummaryNeedsConsent():
        _takeBack(now);
        return false;
      case SummaryServerFailed(:final failure) when _mayBeCutOff(failure):
        if (!await _isStillAllowed()) {
          _takeBack(now);
          return false;
        }
        if (!_isAway && _wasAway) {
          // It came back meanwhile, and [comeBack] has seen to the try.
          _lookAgain = true;
          return false;
        }
        // In the background: the server may be off for the whole night.
        pause.begin(isAway: _isAway);
      default:
        // An answer of the server: nothing was cut off.
        _wasNotCutOff(now);
        pause.begin();
    }
    // Without names there can still be summaries to make.
    return task.isNames;
  }

  void _giveBack(_Try one) {
    if (one.isGivenBack) return;
    one.isGivenBack = true;
    _tries.update(one.key, (n) => n > 0 ? n - 1 : 0, ifAbsent: () => 0);
  }

  void _wasNotCutOff(_Try one) {
    if (_cutOff?.key == one.key) _cutOff = null;
  }

  /// For a request that says nothing about the chapter.
  void _takeBack(_Try one) {
    _giveBack(one);
    _wasNotCutOff(one);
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

  /// Null when it was made, else why not.
  Future<SummaryOutcome?> _make(SummaryService service, _Try now) async {
    final (:book, :textChapter, :isNames) = now.task;
    final void Function() stop;
    final Future<SummaryOutcome?> outcome;
    if (isNames) {
      final job = service.findNames(
        book.id,
        textChapter: textChapter,
        mayAsk: _isStillAllowed,
      );
      (stop, outcome) = (job.stop, job.outcome);
    } else {
      final job = service.summarise(
        book.id,
        SummarySubject.chapter(textChapter),
        mayAsk: _isStillAllowed,
      );
      (stop, outcome) = (job.stop, job.outcome);
    }
    now.stop = stop;
    final unwatch = _watchText(book.id, book.textId, stop);
    try {
      final end = await outcome;
      return end is SummaryReady ? null : end;
    } finally {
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

  /// The next one: of the book played last, its summaries before its names, in
  /// the order of the book; one that was tried before only when there is no
  /// other.
  Future<_Task?> _next() async {
    _Task? later;
    // The last try is kept for the return.
    var leastTries = _isAway ? mostTries - 1 : mostTries;
    for (final book in await _books()) {
      if (_settled[book.id] == book.mark) continue;
      if (!_isFree) return null;
      final missing = await _missing(book);
      if (missing == null) continue;
      var isSettled = true;
      for (final task in missing) {
        final tries = _tries[_keyOf(task)] ?? 0;
        // Not by what holds in the background: the app may come back while
        // this runs, and then a try is left.
        if (tries < mostTries) isSettled = false;
        if (task.isNames && _namesPause.isOn) continue;
        if (tries == 0) return task;
        if (tries < leastTries) {
          leastTries = tries;
          later = task;
        }
      }
      if (isSettled) _settled[book.id] = book.mark;
    }
    return later;
  }

  /// What the finished chapters of [book] lack: a summary where the story so
  /// far needs one, and names. Null when nothing can be said about the book,
  /// for example because the user has not answered yet whether they heard what
  /// lies before.
  Future<List<_Task>?> _missing(StartedBook book) async {
    final state = await (await _service()).recap(book.id);
    if (state is! RecapReady) return null;
    final finished = [
      for (final section in storySections(state.chapters))
        if (section.complete) section,
    ];
    final open = [
      for (final section in finished)
        if (state.summaryOf(SummarySubject.chapter(section.textChapter)) ==
            null)
          section,
    ];
    final text = open.isEmpty ? null : await _heardText(book.id);
    if (open.isNotEmpty && text == null) return null;
    return [
      for (final section in open)
        if (text!.wordsOf(section) >= shortChapterWords)
          (book: book, textChapter: section.textChapter, isNames: false),
      for (final section in finished)
        if (state.names.missing.contains(section.textChapter))
          (book: book, textChapter: section.textChapter, isNames: true),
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
