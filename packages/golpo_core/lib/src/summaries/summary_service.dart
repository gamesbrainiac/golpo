/// Makes the four summaries of what was heard (add-book-summaries design D4 to
/// D8, D14 and D19): a chapter, the story so far, a person and a place.
///
/// - One [HeardText] is taken at the start and used to the end, so a summary
///   states the place its text really reaches, however far the listener has
///   gone on meanwhile.
/// - The model is asked for anew before every request, and with it the
///   consent. A stopped job sends nothing more and stores nothing more.
/// - Before every request the book must still have the same text. When it was
///   removed or replaced, the job ends.
/// - Text that does not fit the context goes out in parts, whose answers are
///   joined, in several steps when they do not fit either.
/// - An answer about text that the server cut off, and one that is empty, is
///   never stored.
/// - Summaries are made one at a time. A long job lets another one in between
///   two chapters, and two that need the same chapter make it once.
///
/// Nothing here logs. Text goes nowhere but to the [SummaryModel].
library;

import 'dart:async';
import 'dart:math' show max, min;

import '../../library/library_repository.dart' show LibraryException;
import '../companion/matching/matter.dart' show MatterPlacement;
import '../search/cancel_token.dart';
import 'ai_server_failure.dart';
import 'heard_before.dart';
import 'heard_plan.dart';
import 'heard_text.dart';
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
/// however much the model reads (D21). In a context of a million tokens the
/// passages for a main character are most of a long book, and a company
/// charges for each of them, for an answer of 80 words. Up to this size, the
/// largest there was before, the request is as large as the context allows.
const _mostContextForName = 131072;

/// A chapter with fewer words ("Part Two", the first lines of one just begun)
/// goes into the story as it is. A summary of 100 words would be longer, and
/// a model fills it with inventions.
const _shortChapterWords = 100;

/// With fewer words heard there is no story of 150 to 250 words to tell.
const _leastStoryWords = 250;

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
  SummaryJob summarise(
    String bookId,
    SummarySubject subject, {
    bool again = false,
  }) {
    final job = SummaryJob._();
    job.outcome = _run(
      job,
      bookId,
      subject,
      again,
    ).whenComplete(() => job._changes.close().ignore());
    return job;
  }

  Future<SummaryOutcome> _run(
    SummaryJob job,
    String bookId,
    SummarySubject subject,
    bool again,
  ) async {
    try {
      while (true) {
        try {
          return await _attempt(job, bookId, subject, again);
        } on _Overtaken {
          // Once more, with all that was heard by now.
          again = false;
        }
      }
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

  static Future<String> _fingerprint(
    HeardText text,
    HeardSection section,
  ) async => SummaryBasis.fingerprintOfText([
    ...SummaryInstructions.usedFor(SummaryKind.chapter),
    ...await _paragraphs(text, section),
  ]);

  /// Runs [work] when no other summary is being made.
  Future<T> _inTurn<T>(SummaryJob job, Future<T> Function() work) async {
    final before = _last;
    final done = Completer<void>();
    // Also after a job that was stopped while it waited, the one before it
    // may still run.
    _last = Future.wait([before, done.future]);
    try {
      await Future.any([before, job._cancel.whenCancelled]);
      job._checkStopped();
      return await work();
    } finally {
      done.complete();
    }
  }
}

/// A summary that is being made.
final class SummaryJob {
  SummaryJob._();

  final _cancel = CancelToken();
  final _changes = StreamController<SummaryProgress>.broadcast();
  SummaryProgress? _progress;

  /// How it ended. It goes on when nobody waits for it.
  late final Future<SummaryOutcome> outcome;

  /// How far it is; null before the first request, and to the end when a
  /// stored summary was enough.
  SummaryProgress? get progress => _progress;

  /// Every change of [progress] from now on; ends with the job.
  Stream<SummaryProgress> get progressChanges => _changes.stream;

  /// Ends the job with [SummaryStopped], and the request that is running.
  void stop() => _cancel.cancel();

  void _tell(SummaryProgress progress) {
    _progress = progress;
    _changes.add(progress);
  }

  void _checkStopped() {
    if (_cancel.isCancelled) {
      throw const AiServerException(AiServerFailure.cancelled);
    }
  }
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

/// What was heard, and what a summary of it is made from.
final class _Heard {
  _Heard(this.text, this.sections, this._fingerprints);

  final HeardText text;

  final List<HeardSection> sections;

  /// One for each section, with the words of the instructions.
  final List<String> _fingerprints;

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

  /// Whether [summary] says what one made from this would.
  bool has(BookSummary summary) {
    final basis = basisOf(summary.subject);
    return basis != null && summary.isCurrent(basis);
  }

  int get storyWords =>
      story.fold(0, (sum, i) => sum + text.wordsOf(sections[i]));

  SummaryBasis chapterBasis(int i) => _basis(i, _fingerprints[i]);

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
        for (final i in used) _fingerprints[i],
      ]),
    );
  }

  SummaryBasis _basis(int last, String fingerprint) => SummaryBasis(
    textId: text.textId,
    reaches: SummaryPlace.endOf(sections[last]),
    fingerprint: fingerprint,
  );
}

/// Tells how many of how many requests of one summary are done.
typedef _Tell = void Function(int done, int total);

/// Makes the summaries of one job from one [_Heard].
final class _Work {
  _Work(this._service, this._job, this._bookId, this._heard);

  final SummaryService _service;
  final SummaryJob _job;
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
        final writer = _Writer(this, await _service._model());
        final text = await write(writer);
        return MadeSummary(text: text, model: writer.modelName);
      },
      again: again,
      cancel: _job._cancel,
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
        final paragraphs = await _paragraphs(_heard.text, section);
        final whole = paragraphs.join('\n\n');
        final needs = await longTextCost(whole);
        if (needs <= writer.room(SummaryInstructions.chapter)) {
          tell(0, 1);
          return writer.ask(SummaryInstructions.chapter, whole);
        }
        final room = writer.room(SummaryInstructions.chapterPart(9999, 9999));
        final pace = Pace();
        final pieces = <String>[];
        for (final p in paragraphs) {
          pieces.addAll(await cutToFit(p, room));
          await pace.giveWay();
        }
        final parts = await packToFit(pieces, room, (p) => p);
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

  Future<BookSummary> _story(SummaryBasis basis, bool again) async {
    final chapters = _heard.story;
    final texts = <int, String>{};
    for (final i in chapters) {
      final section = _heard.sections[i];
      if (_heard.text.wordsOf(section) < _shortChapterWords) {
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
    final name = subject.name!.replaceAll(RegExp(r'\s+'), ' ');
    final query = NameQuery(name);
    final summaries = <String>[];
    for (var i = 0; i < _heard.sections.length; i++) {
      final stored = await _storedChapter(i);
      if (stored != null && query.occursIn(stored)) {
        summaries.add('Chapter ${i + 1}: $stored');
      }
    }
    final instruction = subject.kind == SummaryKind.character
        ? SummaryInstructions.character(name)
        : SummaryInstructions.place(name);
    final room = max(
      0,
      writer.free(instruction, atMost: _mostContextForName) - _headingTokens,
    );
    // At least half is for the passages, which are to be trusted more.
    final (chosen, used) = _byTurns(summaries, room ~/ 2);
    final search = await _heard.text.passagesFor(
      name,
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

/// Asks the model for one summary. All its requests go to the model that was
/// chosen at the start: its name is on the label, and its context size cut the
/// parts.
final class _Writer {
  _Writer(this._work, this._first);

  final _Work _work;
  final SummaryModel? _first;

  String get modelName => _first?.name ?? '';

  /// Tokens left for text beside [instruction] and the answer, in a context
  /// of which [atMost] are used.
  int free(String instruction, {int? atMost}) {
    final context = _first?.contextTokens ?? defaultContextTokens;
    return min(context, atMost ?? context) -
        _answerTokens -
        _frameTokens -
        tokenCost(instruction);
  }

  /// The same, when it is enough to work with.
  int room(String instruction) {
    final tokens = free(instruction);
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
    // The last thing before the request, so that nothing comes between.
    final model = await _work._service._model();
    job._checkStopped();
    if (model == null || _first == null) {
      throw const _Ended(SummaryNeedsConsent());
    }
    if (model.name != _first.name ||
        model.contextTokens != _first.contextTokens) {
      throw const _Ended(SummaryStopped());
    }
    final answer = await model.answer(
      instruction: instruction,
      text: text,
      cancel: job._cancel,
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
