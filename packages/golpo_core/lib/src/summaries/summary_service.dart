/// Makes the four summaries of what was heard (add-book-summaries design D4 to
/// D8, D14 and D19): a chapter, the story so far, a person and a place.
///
/// - One [HeardText] is taken at the start and used to the end, so a summary
///   states the place its text really reaches, however far the listener has
///   gone on meanwhile.
/// - A job belongs to the model there was when it was asked for, also while it
///   waits for its turn. Before every request it is looked at again whether
///   that is still the one, and with it the consent: after any change the job
///   ends, and nothing of the rest goes to another model (D22). A stopped job
///   sends nothing more and stores nothing more.
/// - Before every request the book must still have the same text. When it was
///   removed or replaced, the job ends.
/// - Text that does not fit the context goes out in parts, whose answers are
///   joined, in several steps when they do not fit either.
/// - An answer about text that the server cut off, and one that is empty, is
///   never stored.
/// - Summaries are made one at a time. A long job lets another one in between
///   two chapters, and two that need the same chapter make it once.
/// - The people and places (D20) come in a job of their own,
///   [SummaryService.findNames], which begins no chapter while a summary is
///   asked for, and whose running request a summary that the user asks for
///   stops. That chapter is asked about again afterwards. Whatever happens to it, the summaries stay.
///
/// Nothing here logs. Text goes nowhere but to the [SummaryModel].
library;

import 'dart:async';
import 'dart:math' show max, min;

import '../../library/library_repository.dart' show LibraryException;
import '../companion/matching/matter.dart' show MatterPlacement;
import '../search/cancel_token.dart';
import 'ai_server_failure.dart';
import 'book_names.dart';
import 'heard_before.dart';
import 'heard_plan.dart';
import 'heard_text.dart';
import 'name_answers.dart';
import 'name_instructions.dart';
import 'name_list.dart';
import 'name_query.dart';
import 'pace.dart';
import 'summary_instructions.dart';
import 'summary_model.dart';
import 'summary_outcome.dart';
import 'summary_store.dart';
import 'token_estimate.dart';

/// Kept free in the context for the answer: 250 words, also in a script that
/// needs several tokens for one.
const _answerTokens = 1024;

/// What a server puts around the two messages.
const _frameTokens = 64;

/// With less room than this for text the context is too small to be useful.
const _leastTextTokens = 256;

/// A question about a person or a place uses no more of the context than this,
/// however much the model reads (D21). In a larger context the passages for a
/// main character are soon most of the book: that makes an answer of 80 words
/// no better, and some servers charge for each token.
const _mostContextForName = 32768;

/// A chapter with fewer words ("Part Two", the first lines of one just begun)
/// goes into the story as it is. A summary of 100 words would be longer, and
/// a model fills it with inventions.
const shortChapterWords = 100;

/// With fewer words heard there is no story of 150 to 250 words to tell.
const _leastStoryWords = 250;

/// For each person or place in the answer of the last request about names.
const _tokensForEntry = 20;

/// After so many chapters without names one after the other the job ends: it
/// is the server and not the chapter.
const _mostLostInARow = 2;

/// See the library comment.
final class SummaryService {
  /// Creates the service. [heardText] is `HeardTextSource.of`, [heardBefore]
  /// is `HeardBefore.questionFor`. [model] gives the model to use now, or null
  /// when none is set up or the user has not agreed; it is called before every
  /// request.
  ///
  /// [model] must read the provider that takes a model back
  /// (`summaryModelProvider` of the app) anew each time, and never hand out one
  /// that was kept or made elsewhere. Only that one fails with
  /// [AiServerFailure.cancelled] when the server is changed or removed or the
  /// consent is withdrawn, which also ends a request that is running. This
  /// service cannot notice that by itself.
  SummaryService({
    required this._heardText,
    required this._heardBefore,
    required this._store,
    required this._model,
  });

  final Future<HeardText?> Function(String bookId) _heardText;
  final Future<HeardBeforeQuestion?> Function(String bookId) _heardBefore;
  final SummaryStore _store;
  final FutureOr<SummaryModel?> Function() _model;

  /// Over when nobody is making a summary.
  Future<void> _last = Future.value();

  /// The summaries that were asked for and have not ended.
  final _asked = <Future<void>>{};

  /// The names that are being found.
  final _finding = <NamesJob>{};

  /// How often names were looked for in vain, by the fingerprint of the
  /// chapter. Others go first, so that one bad chapter does not keep the later
  /// ones from being tried.
  final _lost = <String, int>{};

  /// What there is to show for [bookId]. Sends nothing. Fails with a
  /// [LibraryException] when the library cannot be read.
  Future<RecapState> recap(String bookId) async {
    try {
      final heard = await _heardOf(bookId);
      final summaries = <BookSummary>[];
      final earlier = <BookSummary>[];
      final cuts = <SummaryPlace, _Heard?>{};
      for (final s in await _store.all(bookId)) {
        if (heard.has(s)) {
          summaries.add(s);
          continue;
        }
        if (!cuts.containsKey(s.reaches)) {
          cuts[s.reaches] = await _heardUpTo(heard, s.reaches);
        }
        if (cuts[s.reaches]?.has(s) ?? false) earlier.add(s);
      }
      return RecapReady(
        chapters: heard.sections,
        leftOut: heard.text.plan.leftOut,
        summaries: summaries,
        earlier: earlier,
        names: (await _namesOf(bookId, heard)).shown,
      );
    } on _Unavailable catch (e) {
      return e.why;
    }
  }

  /// Starts to get the summary of [subject] in [bookId]: the stored one when
  /// it is current, else, or when the user wants a new one ([again]), one from
  /// the model. For the story so far the missing chapter summaries are made
  /// first, and stored one by one; [again] does not make those again.
  ///
  /// It needs no consent to call this: without one it ends with
  /// [SummaryNeedsConsent] and nothing was sent, so ask then and call it once
  /// more.
  ///
  /// When another job has meanwhile stored one that reaches further and is
  /// current, that one is the result: it is never replaced by an older one.
  ///
  /// [mayAsk] is for work that nobody waits for: it is awaited before every
  /// request, and a no ends the job with [SummaryStopped] before that request.
  SummaryJob summarise(
    String bookId,
    SummarySubject subject, {
    bool again = false,
    Future<bool> Function()? mayAsk,
  }) {
    final job = SummaryJob._(mayAsk, _model);
    job.outcome = _run(
      job,
      bookId,
      subject,
      again,
    ).whenComplete(() => job._changes.close().ignore());
    final ended = job.outcome.then<void>((_) {});
    _asked.add(ended);
    ended.whenComplete(() => _asked.remove(ended)).ignore();
    return job;
  }

  /// Starts to find the people and places of [bookId] in the chapters heard
  /// whose names are missing, and to join them into one list. What is there
  /// already is not made again, so this can be called after every story so far:
  /// with nothing to do it sends nothing and ends at once.
  ///
  /// The names of each chapter are stored as soon as they are found, and a
  /// chapter whose names were lost is tried again by the next job. The list is
  /// in [recap] (`RecapReady.names`).
  ///
  /// A summary that the user asks for goes first: the request that is running
  /// for the names is stopped, and made again when no summary is asked for any
  /// more. The job goes on by itself, so nothing has to be started again; only
  /// its progress stands still, or goes back to the start of the chapter.
  ///
  /// Like [summarise] it takes its text at the start, and asks for the model,
  /// and with it the consent, before every request.
  ///
  /// For work that nobody waits for there are [mayAsk], as at [summarise], and
  /// [textChapter]: then only the names of that chapter are found, and the list
  /// is not joined.
  NamesJob findNames(
    String bookId, {
    int? textChapter,
    Future<bool> Function()? mayAsk,
  }) {
    final job = NamesJob._(mayAsk, _model);
    _finding.add(job);
    job.outcome = _ending(() => _findNames(job, bookId, textChapter))
        .whenComplete(() {
          _finding.remove(job);
          job._changes.close().ignore();
        });
    return job;
  }

  Future<SummaryOutcome> _run(
    SummaryJob job,
    String bookId,
    SummarySubject subject,
    bool again,
  ) async => (await _ending(() async {
    while (true) {
      try {
        return await _attempt(job, bookId, subject, again);
      } on _Overtaken {
        // Once more, with all that was heard by now.
        again = false;
      }
    }
  }))!;

  /// What [work] gives, or how it ended otherwise.
  static Future<SummaryOutcome?> _ending(
    Future<SummaryOutcome?> Function() work,
  ) async {
    try {
      return await work();
    } on _Unavailable catch (e) {
      return e.why;
    } on _Ended catch (e) {
      return e.outcome;
    } on AiServerException catch (e) {
      return switch (e.failure) {
        AiServerFailure.cancelled => const SummaryStopped(),
        AiServerFailure.noConsent => const SummaryNeedsConsent(),
        _ => SummaryServerFailed(e.failure, statusCode: e.statusCode),
      };
    } on LibraryException {
      return const SummaryStorageFailed();
    } on Object {
      return const SummaryFailed();
    }
  }

  Future<SummaryOutcome?> _findNames(
    NamesJob job,
    String bookId,
    int? only,
  ) async {
    final heard = await _heardOf(bookId);
    job._checkEnded();
    final work = _Work(this, job, bookId, heard);
    final names = await _namesOf(bookId, heard);
    if (names.shown.isComplete) return null;
    int lost(int i) => _lost[heard._fingerprints[i].names] ?? 0;
    final missing = [
      for (final i in heard.named)
        if (heard.sections[i].textChapter case final c
            when names.shown.missing.contains(c) && (only ?? c) == c)
          i,
    ]..sort((a, b) => lost(a) != lost(b) ? lost(a) - lost(b) : a - b);
    final steps = missing.length + (only == null ? 1 : 0);
    SummaryOutcome? why;
    var inARow = 0;
    for (final (step, i) in missing.indexed) {
      final ended = await _namesTurn(
        job,
        () => work.findNames(
          i,
          (done, total) => job._tell(
            SummaryProgress(
              done: step,
              total: steps,
              textChapter: heard.sections[i].textChapter,
              inside: done / total,
            ),
          ),
        ),
      );
      if (ended == null) {
        inARow = 0;
        continue;
      }
      if (!_costsOneChapter(ended)) return ended;
      why = ended;
      _lost.update(
        heard._fingerprints[i].names,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
      if (++inARow == _mostLostInARow) return why;
    }
    if (only != null) return why;
    final ended = await _namesTurn(job, () {
      job._tell(SummaryProgress(done: missing.length, total: steps));
      return work.joinNames();
    });
    return ended ?? why;
  }

  /// Runs [work] when nobody asks for a summary, and again when it was stopped
  /// for one. Gives null, or how it ended otherwise.
  Future<SummaryOutcome?> _namesTurn(
    NamesJob job,
    Future<void> Function() work,
  ) async {
    while (true) {
      await _whenNobodyAsks(job);
      job._beginTurn();
      final ended = await _ending(() async {
        await _inTurn(job, work);
        return null;
      });
      if (ended is! SummaryStopped || !job._hasGivenWay) return ended;
    }
  }

  /// Whether another chapter can go better: it was too much for the server, or
  /// the answer was no good.
  static bool _costsOneChapter(SummaryOutcome ended) => switch (ended) {
    SummaryTextCutOff() => true,
    SummaryServerFailed(:final failure) => switch (failure) {
      AiServerFailure.timeout ||
      AiServerFailure.refused ||
      AiServerFailure.tooLarge ||
      AiServerFailure.invalidAnswer ||
      AiServerFailure.answerCutOff => true,
      _ => false,
    },
    _ => false,
  };

  /// Waits while a summary is asked for: it goes first, with all its chapters.
  Future<void> _whenNobodyAsks(NamesJob job) async {
    while (_asked.isNotEmpty) {
      await Future.any([Future.wait(_asked), job._cancel.whenCancelled]);
      job._checkEnded();
    }
  }

  /// The stored names of [bookId] that come from what is [heard].
  Future<_Names> _namesOf(String bookId, _Heard heard) async {
    final cuts = <SummaryPlace, String?>{};
    Future<bool> isHeard(SummaryPlace place, String fingerprint) async {
      final at = heard.sections.indexWhere(
        (s) => s.textChapter == place.textChapter,
      );
      if (at < 0 || !heard.story.contains(at)) return false;
      if (place == SummaryPlace.endOf(heard.sections[at])) {
        return fingerprint == heard._fingerprints[at].names;
      }
      if (!cuts.containsKey(place)) {
        final cut = await _heardUpTo(heard, place);
        cuts[place] = cut?._fingerprints.last.names;
      }
      return cuts[place] == fingerprint;
    }

    final chapters = <int, ChapterNames>{};
    for (final names in await _store.chapterNames(bookId)) {
      if (await isHeard(names.reaches, names.fingerprint)) {
        chapters[names.reaches.textChapter] = names;
      }
    }
    // All or nothing: a line that was joined can come from any of them.
    var joined = await _store.joinedNames(bookId);
    for (final (place, fingerprint)
        in joined?.chapters ?? const <(SummaryPlace, String)>[]) {
      if (await isHeard(place, fingerprint)) continue;
      joined = null;
      break;
    }
    return _Names(heard, chapters, joined);
  }

  Future<SummaryOutcome> _attempt(
    SummaryJob job,
    String bookId,
    SummarySubject subject,
    bool again,
  ) async {
    final heard = await _heardOf(bookId);
    job._checkStopped();
    final basis = heard.basisOf(subject);
    if (basis == null) {
      return SummaryNothingHeard(heard.text.plan.leftOut);
    }
    if (!again) {
      final stored = await _store.read(bookId, subject);
      if (stored != null && stored.isCurrent(basis)) {
        return SummaryReady(stored);
      }
    }
    if (subject.kind == SummaryKind.storySoFar &&
        heard.storyWords < _leastStoryWords) {
      return const SummaryTooLittleHeard();
    }
    final work = _Work(this, job, bookId, heard);
    return SummaryReady(await work.make(subject, basis, again));
  }

  /// Whether a stored summary fits what is heard by now.
  Future<bool> _isCurrentNow(String bookId, BookSummary stored) async {
    try {
      final basis = (await _heardOf(bookId)).basisOf(stored.subject);
      return basis != null && stored.isCurrent(basis);
    } on _Unavailable {
      return false;
    }
  }

  Future<_Heard> _heardOf(String bookId) async {
    final text = await _heardText(bookId);
    if (text == null) throw const _Unavailable(SummaryNeedsText());
    final question = await _heardBefore(bookId);
    if (question != null) {
      throw _Unavailable(SummaryAsksHeardBefore(question));
    }
    if (text.plan.isEmpty) {
      throw _Unavailable(SummaryNothingHeard(text.plan.leftOut));
    }
    final sections = text.plan.sections;
    return _Heard(text, sections, [
      for (final section in sections) await _fingerprint(text, section),
    ]);
  }

  /// [heard] as it was when [place] was the furthest place, or null when that
  /// place is not in what counts as heard now.
  Future<_Heard?> _heardUpTo(_Heard heard, SummaryPlace place) async {
    final at = heard.sections.indexWhere(
      (s) =>
          s.audioChapter == place.audioChapter &&
          s.textChapter == place.textChapter,
    );
    if (at < 0) return null;
    final last = heard.sections[at];
    final blocks = [
      for (final (first, end) in last.blocks)
        if (first < place.blockEnd) (first, min(end, place.blockEnd)),
    ];
    if (blocks.isEmpty || blocks.last.$2 != place.blockEnd) return null;
    final cut = HeardSection(
      audioChapter: last.audioChapter,
      textChapter: last.textChapter,
      matter: last.matter,
      complete: last.complete && blocks.last == last.blocks.last,
      blocks: blocks,
    );
    return _Heard(
      heard.text,
      [...heard.sections.take(at), cut],
      [...heard._fingerprints.take(at), await _fingerprint(heard.text, cut)],
    );
  }

  static Future<_Fingerprints> _fingerprint(
    HeardText text,
    HeardSection section,
  ) async {
    final paragraphs = await _paragraphs(text, section);
    return (
      summary: await SummaryBasis.fingerprintOfText([
        ...SummaryInstructions.usedFor(SummaryKind.chapter),
        ...paragraphs,
      ]),
      names: await SummaryBasis.fingerprintOfText([
        NameInstructions.chapter,
        ...paragraphs,
      ]),
    );
  }

  /// Runs [work] when no other summary is being made.
  Future<T> _inTurn<T>(_Job job, Future<T> Function() work) async {
    if (job is SummaryJob && job._mayAsk == null) {
      for (final names in _finding) {
        names._giveWay();
      }
    }
    final before = _last;
    final done = Completer<void>();
    // Also after a job that was stopped while it waited, the one before it
    // may still run.
    _last = Future.wait([before, done.future]);
    try {
      await Future.any([before, job._token.whenCancelled]);
      job._checkStopped();
      return await work();
    } finally {
      done.complete();
    }
  }
}

/// What [SummaryJob] and [NamesJob] have in common.
abstract final class _Job {
  _Job(this._mayAsk, FutureOr<SummaryModel?> Function() model)
    : _model = Future.sync(model)..ignore();

  final Future<bool> Function()? _mayAsk;

  /// The model of the whole job, taken when it was asked for; null without a
  /// consent. An error counts only when a request has to be made.
  final Future<SummaryModel?> _model;
  final _cancel = CancelToken();
  final _changes = StreamController<SummaryProgress>.broadcast();
  SummaryProgress? _progress;

  /// How far it is; null before the first request, and to the end when nothing
  /// had to be made.
  SummaryProgress? get progress => _progress;

  /// Every change of [progress] from now on; ends with the job.
  Stream<SummaryProgress> get progressChanges => _changes.stream;

  /// Ends the job with [SummaryStopped], and the request that is running. What
  /// was finished before stays.
  void stop() => _cancel.cancel();

  void _tell(SummaryProgress progress) {
    _progress = progress;
    _changes.add(progress);
  }

  /// What stops the request that is running.
  CancelToken get _token => _cancel;

  void _checkStopped() => _check(_token);

  static void _check(CancelToken token) {
    if (token.isCancelled) {
      throw const AiServerException(AiServerFailure.cancelled);
    }
  }
}

/// A summary that is being made.
final class SummaryJob extends _Job {
  SummaryJob._(super._mayAsk, super.model);

  /// How it ended. It goes on when nobody waits for it.
  late final Future<SummaryOutcome> outcome;
}

/// The names of a book that are being found. A step of its progress is a
/// chapter, and the last one joins them.
final class NamesJob extends _Job {
  NamesJob._(super._mayAsk, super.model);

  /// For one chapter, or for joining them: a summary stops this alone.
  var _turn = CancelToken();

  @override
  CancelToken get _token => _turn;

  @override
  void stop() {
    super.stop();
    _turn.cancel();
  }

  void _giveWay() => _turn.cancel();

  /// Whether the turn was stopped for a summary and not by [stop].
  bool get _hasGivenWay => _turn.isCancelled && !_cancel.isCancelled;

  void _beginTurn() {
    if (!_cancel.isCancelled) _turn = CancelToken();
  }

  void _checkEnded() => _Job._check(_cancel);

  /// Null when everything that was asked for is there. Otherwise why something is still missing,
  /// with the same meaning as for a summary: what was found is in the list all
  /// the same. It goes on when nobody waits for it.
  late final Future<SummaryOutcome?> outcome;
}

/// Ends the work on a request with [outcome].
final class _Ended implements Exception {
  const _Ended(this.outcome);

  final SummaryOutcome outcome;
}

/// There is nothing to work with.
final class _Unavailable implements Exception {
  const _Unavailable(this.why);

  final SummaryUnavailable why;
}

/// Another job has stored a summary that reaches further than this one would.
final class _Overtaken implements Exception {
  const _Overtaken();
}

Future<List<String>> _paragraphs(HeardText text, HeardSection section) async =>
    await text.paragraphsOf(section) ??
    (throw const _Unavailable(SummaryTextUnreadable()));

/// Of the text of one chapter, each with the words of its instructions.
typedef _Fingerprints = ({String summary, String names});

/// What was heard, and what a summary of it is made from.
final class _Heard {
  _Heard(this.text, this.sections, this._fingerprints);

  final HeardText text;

  final List<HeardSection> sections;

  /// One for each section.
  final List<_Fingerprints> _fingerprints;

  /// The sections that tell the story: without a preface or a licence that
  /// was read out, unless there is nothing else.
  late final List<int> story = () {
    final all = [for (var i = 0; i < sections.length; i++) i];
    final body = [
      for (final i in all)
        if (sections[i].matter == MatterPlacement.body) i,
    ];
    return body.isEmpty ? all : body;
  }();

  /// The sections that names are looked for in: those the story has a summary
  /// of.
  late final List<int> named = [
    for (final i in story)
      if (text.wordsOf(sections[i]) >= shortChapterWords) i,
  ];

  /// The text chapters of the story, in order.
  late final List<int> order = [for (final i in story) sections[i].textChapter];

  /// Whether [summary] says what one made from this would.
  bool has(BookSummary summary) {
    final basis = basisOf(summary.subject);
    return basis != null && summary.isCurrent(basis);
  }

  int get storyWords =>
      story.fold(0, (sum, i) => sum + text.wordsOf(sections[i]));

  SummaryBasis chapterBasis(int i) => _basis(i, _fingerprints[i].summary);

  /// Null for a chapter of which nothing was heard.
  SummaryBasis? basisOf(SummarySubject subject) {
    if (subject.kind == SummaryKind.chapter) {
      final i = sections.indexWhere(
        (s) => s.textChapter == subject.textChapter,
      );
      return i < 0 ? null : chapterBasis(i);
    }
    final used = subject.kind == SummaryKind.storySoFar
        ? story
        : [for (var i = 0; i < sections.length; i++) i];
    return _basis(
      used.last,
      SummaryBasis.fingerprintOf([
        ...SummaryInstructions.usedFor(subject.kind),
        for (final i in used) _fingerprints[i].summary,
      ]),
    );
  }

  SummaryBasis _basis(int last, String fingerprint) => SummaryBasis(
    textId: text.textId,
    reaches: SummaryPlace.endOf(sections[last]),
    fingerprint: fingerprint,
  );
}

/// The names there are for what was [heard].
final class _Names {
  _Names(this.heard, this.chapters, this.joined);

  final _Heard heard;

  /// By text chapter. One may reach less far than was heard by now.
  final Map<int, ChapterNames> chapters;

  /// The last list, if all of it comes from what was heard.
  final JoinedNames? joined;

  late final Map<int, SummaryPlace> _inList = {
    for (final (place, _)
        in joined?.chapters ?? const <(SummaryPlace, String)>[])
      place.textChapter: place,
  };

  /// The chapters that [joined] does not have, or not so far.
  late final List<ChapterNames> fresh = [
    for (final c in heard.order)
      if (chapters[c] case final names?
          when _inList[c] == null || names.reaches.isAfter(_inList[c]!))
        names,
  ];

  /// What [entries] come from.
  late final List<(SummaryPlace, String)> sources = [
    for (final (place, fingerprint)
        in joined?.chapters ?? const <(SummaryPlace, String)>[])
      if (!fresh.any((f) => f.reaches.textChapter == place.textChapter))
        (place, fingerprint),
    for (final f in fresh) (f.reaches, f.fingerprint),
  ];

  late final List<NameEntry> entries = addChapters(
    joined?.entries ?? const [],
    fresh,
    heard.order,
  );

  late final BookNames shown = BookNames(
    entries: [
      for (final e in _byWeight())
        HeardName(
          kind: e.kind,
          names: e.names,
          line: e.line,
          textChapters: e.textChapters,
        ),
    ],
    missing: [
      for (final i in heard.named)
        if (chapters[heard.sections[i].textChapter]?.fingerprint !=
            heard._fingerprints[i].names)
          heard.sections[i].textChapter,
    ],
    isJoined: fresh.isEmpty,
    reaches: sources.isEmpty
        ? null
        : sources.map((s) => s.$1).reduce((a, b) => b.isAfter(a) ? b : a),
    model: fresh.lastOrNull?.model ?? joined?.model,
  );

  List<NameEntry> _byWeight() {
    final weighed = entries.indexed.toList()
      ..sort((a, b) {
        final byKind = a.$2.kind.index - b.$2.kind.index;
        if (byKind != 0) return byKind;
        final byChapters = b.$2.textChapters.length - a.$2.textChapters.length;
        return byChapters != 0 ? byChapters : a.$1 - b.$1;
      });
    return [for (final (_, e) in weighed) e];
  }

  /// All names of the person or place [subject], the one of it first. Only
  /// that one when the list does not have it, or has several it could be.
  List<String> allNamesOf(SummarySubject subject) {
    final name = subject.name!;
    final key = NameQuery(name).key;
    final having = [
      for (final e in entries)
        if (e.kind == subject.kind && e.keys.contains(key)) e,
    ];
    final first = [
      for (final e in having)
        if (NameQuery(e.names.first).key == key) e,
    ];
    final meant = first.length == 1 ? first : having;
    return [
      name,
      if (meant.length == 1)
        for (final n in meant.single.names)
          if (NameQuery(n).key != key) n,
    ];
  }
}

/// Tells how many of how many requests of one summary are done.
typedef _Tell = void Function(int done, int total);

/// Makes the summaries or the names of one job from one [_Heard].
final class _Work {
  _Work(this._service, this._job, this._bookId, this._heard);

  final SummaryService _service;
  final _Job _job;
  final String _bookId;
  final _Heard _heard;

  SummaryStore get _store => _service._store;

  Future<BookSummary> make(
    SummarySubject subject,
    SummaryBasis basis,
    bool again,
  ) => switch (subject.kind) {
    SummaryKind.chapter => _chapter(
      _heard.sections.indexWhere((s) => s.textChapter == subject.textChapter),
      again: again,
      tell: (done, total) => _job._tell(
        SummaryProgress(
          done: done,
          total: total,
          textChapter: subject.textChapter,
        ),
      ),
    ),
    SummaryKind.storySoFar => _story(basis, again),
    SummaryKind.character || SummaryKind.place => _named(subject, basis, again),
  };

  Future<BookSummary> _obtain(
    SummarySubject subject,
    SummaryBasis basis,
    bool again,
    Future<String> Function(_Writer writer) write,
  ) => _service._inTurn(_job, () async {
    // Nobody else writes one before this turn is over.
    final stored = await _store.read(_bookId, subject);
    if (stored != null &&
        stored.reaches.isAfter(basis.reaches) &&
        await _service._isCurrentNow(_bookId, stored)) {
      throw const _Overtaken();
    }
    return _store.obtain(
      _bookId,
      subject,
      basis,
      () async {
        final writer = _Writer(this, await _job._model);
        final text = await write(writer);
        return MadeSummary(text: text, model: writer.modelName);
      },
      again: again,
      cancel: _job._token,
    );
  });

  Future<BookSummary> _chapter(
    int i, {
    required _Tell tell,
    bool again = false,
  }) {
    final section = _heard.sections[i];
    return _obtain(
      SummarySubject.chapter(section.textChapter),
      _heard.chapterBasis(i),
      again,
      (writer) async {
        final parts = await _partsOf(
          section,
          whole: writer.room(SummaryInstructions.chapter),
          each: () => writer.room(SummaryInstructions.chapterPart(9999, 9999)),
        );
        if (parts.length == 1) {
          tell(0, 1);
          return writer.ask(
            SummaryInstructions.chapter,
            parts.single.join('\n\n'),
          );
        }
        final answers = <_Piece>[];
        for (final (at, part) in parts.indexed) {
          tell(at, parts.length + 1);
          answers.add((
            first: at + 1,
            last: at + 1,
            text: await writer.ask(
              SummaryInstructions.chapterPart(at + 1, parts.length),
              part.join('\n\n'),
            ),
          ));
        }
        tell(parts.length, parts.length + 1);
        // Two parts or more are always longer than what this asks for.
        const join = SummaryInstructions.joinParts;
        return _join(writer, join, join, 'Part', answers);
      },
    );
  }

  /// The paragraphs of [section] in one piece when they cost at most [whole],
  /// else in parts that cost at most [each]; a paragraph that is longer is cut.
  Future<List<List<String>>> _partsOf(
    HeardSection section, {
    required int whole,
    required int Function() each,
  }) async {
    final paragraphs = await _paragraphs(_heard.text, section);
    if (await longTextCost(paragraphs.join('\n\n')) <= whole) {
      return [paragraphs];
    }
    final room = each();
    final pace = Pace();
    final pieces = <String>[];
    for (final p in paragraphs) {
      pieces.addAll(await cutToFit(p, room));
      await pace.giveWay();
    }
    return packToFit(pieces, room, (p) => p);
  }

  /// Finds and stores the names of section [i], unless another job has done it
  /// meanwhile. Call it in turn.
  Future<void> findNames(int i, _Tell tell) async {
    final section = _heard.sections[i];
    final reaches = SummaryPlace.endOf(section);
    final fingerprint = _heard._fingerprints[i].names;
    for (final stored in await _store.chapterNames(_bookId)) {
      if (stored.reaches.textChapter != section.textChapter) continue;
      if (stored.fingerprint == fingerprint) return;
      if (stored.reaches.isAfter(reaches) &&
          (await _namesNow()).chapters[section.textChapter]?.fingerprint ==
              stored.fingerprint) {
        return;
      }
    }
    final writer = _Writer(this, await _job._model);
    const instruction = NameInstructions.chapter;
    final room = writer.room(instruction);
    final parts = await _partsOf(section, whole: room, each: () => room);
    final found = <List<FoundName>>[];
    for (final (at, part) in parts.indexed) {
      tell(at, parts.length);
      final answer = await writer.ask(instruction, part.join('\n\n'));
      found.add(
        await readNames(answer, part) ??
            (throw const AiServerException(AiServerFailure.invalidAnswer)),
      );
    }
    await _store.writeChapterNames(
      _bookId,
      _heard.text.textId,
      ChapterNames(
        reaches: reaches,
        fingerprint: fingerprint,
        model: writer.modelName,
        parts: found,
      ),
      cancel: _job._token,
    );
  }

  Future<_Names> _namesNow() async =>
      _service._namesOf(_bookId, await _service._heardOf(_bookId));

  /// Joins the names of all chapters and stores the list, unless another job
  /// has stored one that reaches further. Call it in turn.
  Future<void> joinNames() async {
    final names = await _service._namesOf(_bookId, _heard);
    if (names.fresh.isEmpty) return;
    if (names.joined == null &&
        await _store.joinedNames(_bookId) != null &&
        (await _namesNow()).joined != null) {
      return;
    }
    final writer = _Writer(this, await _job._model);
    const instruction = NameInstructions.join;
    final order = _heard.order;
    var entries = names.entries;
    var model = names.fresh.last.model;
    if (entries.length > 1) {
      final asked = withoutLeast(
        entries,
        order,
        fits: (count, cost) {
          final room = writer.free(
            instruction,
            answer: max(_answerTokens, count * _tokensForEntry),
          );
          return room >= _leastTextTokens && cost <= room;
        },
      );
      if (asked.length < 2) throw const _Ended(SummaryTextCutOff());
      final answer = await writer.ask(instruction, listFor(asked, order));
      model = writer.modelName;
      entries =
          joinByAnswer(answer, asked, entries, order) ??
          (throw const AiServerException(AiServerFailure.invalidAnswer));
    }
    await _store.writeJoinedNames(
      _bookId,
      _heard.text.textId,
      JoinedNames(chapters: names.sources, entries: entries, model: model),
      cancel: _job._token,
    );
  }

  Future<BookSummary> _story(SummaryBasis basis, bool again) async {
    final chapters = _heard.story;
    final texts = <int, String>{};
    for (final i in chapters) {
      final section = _heard.sections[i];
      if (_heard.text.wordsOf(section) < shortChapterWords) {
        texts[i] = (await _paragraphs(_heard.text, section)).join('\n\n');
      } else if (await _storedChapter(i) case final stored?) {
        texts[i] = stored;
      }
    }
    final missing = [
      for (final i in chapters)
        if (!texts.containsKey(i)) i,
    ];
    final steps = missing.length + 1;
    for (final (step, i) in missing.indexed) {
      final made = await _chapter(
        i,
        tell: (done, total) => _job._tell(
          SummaryProgress(
            done: step,
            total: steps,
            textChapter: _heard.sections[i].textChapter,
            inside: done / total,
          ),
        ),
      );
      texts[i] = made.text;
    }
    return _obtain(const SummarySubject.storySoFar(), basis, again, (writer) {
      _job._tell(SummaryProgress(done: missing.length, total: steps));
      const story = SummaryInstructions.storySoFar;
      const step = SummaryInstructions.storyStep;
      return _join(writer, story, step, 'Chapter', [
        for (final (at, i) in chapters.indexed)
          (first: at + 1, last: at + 1, text: texts[i]!),
      ]);
    });
  }

  /// The stored summary of section [i], if it is current: another one may
  /// tell more than was heard.
  Future<String?> _storedChapter(int i) async {
    final stored = await _store.read(
      _bookId,
      SummarySubject.chapter(_heard.sections[i].textChapter),
    );
    return stored != null && stored.isCurrent(_heard.chapterBasis(i))
        ? stored.text
        : null;
  }

  Future<BookSummary> _named(
    SummarySubject subject,
    SummaryBasis basis,
    bool again,
  ) => _obtain(subject, basis, again, (writer) async {
    final [name, ...also] = [
      for (final n in (await _service._namesOf(
        _bookId,
        _heard,
      )).allNamesOf(subject))
        n.replaceAll(RegExp(r'\s+'), ' '),
    ];
    final queries = [name, ...also].map(NameQuery.new).toList();
    final called = [
      name,
      if (also.isNotEmpty) 'also called ${also.join(' or ')}',
    ].join(', ');
    final summaries = <String>[];
    for (var i = 0; i < _heard.sections.length; i++) {
      final stored = await _storedChapter(i);
      if (stored != null && queries.any((q) => q.occursIn(stored))) {
        summaries.add('Chapter ${i + 1}: $stored');
      }
    }
    final instruction = subject.kind == SummaryKind.character
        ? SummaryInstructions.character(called)
        : SummaryInstructions.place(called);
    final room = max(
      0,
      writer.free(instruction, atMost: _mostContextForName) - _headingTokens,
    );
    // At least half is for the passages, which are to be trusted more.
    final (chosen, used) = _byTurns(summaries, room ~/ 2);
    final search = await _heard.text.passagesFor(
      name,
      also: also,
      budget: room - used,
      cost: tokenCost,
    );
    final passages = switch (search) {
      NameFound(:final passages) => [for (final p in passages) p.text],
      NameNotHeard() => const <String>[],
      HeardTextUnreadable() => throw const _Unavailable(
        SummaryTextUnreadable(),
      ),
    };
    if (search is NameNotHeard && summaries.isEmpty) {
      throw const _Ended(SummaryNameNotHeard());
    }
    if (chosen.isEmpty && passages.isEmpty) {
      throw const _Ended(SummaryTextCutOff());
    }
    _job._tell(const SummaryProgress(done: 0, total: 1));
    return writer.ask(
      instruction,
      'SUMMARIES\n${chosen.join('\n\n')}\n\n'
      'PASSAGES\n${passages.join('\n\n')}',
    );
  });

  /// One text from [pieces], called "Part 1" or "Chapter 1" by [word]. When
  /// they do not fit, neighbours are joined by [step] first, as often as
  /// needed.
  Future<String> _join(
    _Writer writer,
    String instruction,
    String step,
    String word,
    List<_Piece> pieces,
  ) async {
    final room = min(writer.room(instruction), writer.room(step));
    String labelled(_Piece p) => p.first == p.last
        ? '$word ${p.first}: ${p.text}'
        : '${word}s ${p.first} to ${p.last}: ${p.text}';
    int cost(List<_Piece> all) =>
        all.fold(0, (sum, p) => sum + tokenCost(labelled(p)));

    var now = pieces;
    while (true) {
      final groups = await packToFit(
        [
          for (final p in now)
            for (final text in await cutToFit(p.text, room - _headingTokens))
              (first: p.first, last: p.last, text: text),
        ],
        room,
        labelled,
      );
      String textOf(List<_Piece> group) => group.map(labelled).join('\n\n');
      if (groups.length == 1) {
        return writer.ask(instruction, textOf(groups.single));
      }
      final next = <_Piece>[
        for (final group in groups)
          // One that is left alone is short enough, unless it was cut or
          // leaves no room for a neighbour in the next round either.
          if (group.length == 1 &&
              now.contains(group.single) &&
              cost(group) * 2 < room)
            group.single
          else
            (
              first: group.first.first,
              last: group.last.last,
              text: await writer.ask(step, textOf(group)),
            ),
      ];
      // It does not get shorter, and would be asked for ever. Only a larger
      // context helps.
      if (cost(next) * 10 > cost(now) * 9) {
        throw const _Ended(SummaryTextCutOff());
      }
      now = next;
    }
  }
}

/// The summary of the parts or chapters [first] to [last].
typedef _Piece = ({int first, int last, String text});

/// Room for "Chapters 100 to 120: " or for the two headings of a name.
const _headingTokens = 32;

/// Those of [texts] that fit [budget], in order, the first and the latest ones
/// first as [HeardText.passagesFor] does it, and what they cost.
(List<String>, int) _byTurns(List<String> texts, int budget) {
  final taken = <int>{};
  var used = 0;
  for (var turn = 0; turn < texts.length; turn++) {
    final i = turn.isEven ? turn ~/ 2 : texts.length - 1 - turn ~/ 2;
    final cost = tokenCost(texts[i]);
    if (used + cost > budget) continue;
    taken.add(i);
    used += cost;
  }
  return (
    [
      for (final (i, text) in texts.indexed)
        if (taken.contains(i)) text,
    ],
    used,
  );
}

/// Asks the model of the job for one summary: its name is on the label, and its
/// context size cut the parts.
final class _Writer {
  _Writer(this._work, this._first);

  final _Work _work;
  final SummaryModel? _first;

  String get modelName => _first?.name ?? '';

  /// Tokens left for text beside [instruction] and the [answer], in a context
  /// of which [atMost] are used.
  int free(String instruction, {int answer = _answerTokens, int? atMost}) {
    final context = _first?.contextTokens ?? defaultContextTokens;
    return min(context, atMost ?? context) -
        answer -
        _frameTokens -
        tokenCost(instruction);
  }

  /// The same, when it is enough to work with.
  int room(String instruction, {int answer = _answerTokens}) {
    final tokens = free(instruction, answer: answer);
    if (tokens < _leastTextTokens) throw const _Ended(SummaryTextCutOff());
    return tokens;
  }

  /// The answer to one request, checked.
  Future<String> ask(String instruction, String text) async {
    final job = _work._job;
    job._checkStopped();
    final textId = _work._heard.text.textId;
    if (!await _work._store.hasText(_work._bookId, textId)) {
      throw const _Ended(SummaryStopped());
    }
    if (job._mayAsk case final mayAsk? when !await mayAsk()) {
      throw const _Ended(SummaryStopped());
    }
    // The last thing before the request, so that nothing comes between.
    final model = await _work._service._model();
    job._checkStopped();
    if (_first == null) throw const _Ended(SummaryNeedsConsent());
    // Gone, or another one: the source was changed, or another one chosen,
    // perhaps with the same model. The rest of the text is not for it (D22).
    if (model != _first) {
      throw const _Ended(SummaryStopped());
    }
    final answer = await _first.answer(
      instruction: instruction,
      text: text,
      cancel: job._token,
    );
    job._checkStopped();
    final sent = await estimateLongText(text);
    final expected = estimateTokens(instruction).expected + sent.expected;
    // Zero is how some servers say nothing (D14: then it is not judged).
    if (answer.readTokens case final read? when read > 0) {
      if (read * 2 < expected) throw const _Ended(SummaryTextCutOff());
    }
    final words = answer.text.trim();
    if (words.isEmpty) {
      throw const AiServerException(AiServerFailure.invalidAnswer);
    }
    return words;
  }
}
