/// Keeps the summaries of a book, and the people and places found in it, and
/// says when a summary can be used again (add-book-summaries design D8 and D20).
/// Making them is not done here.
///
/// They are removed with the book (foreign key) and with its text (every
/// unlink and replacement, see `PreservedBookData`), and are never part of a
/// backup. No error holds a summary, a name or book text.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../library/db/library_database.dart';
import '../../library/library_repository.dart';
import '../search/cancel_token.dart';
import 'ai_server_failure.dart';
import 'heard_plan.dart';
import 'name_list.dart';
import 'name_query.dart';
import 'name_rows.dart';
import 'pace.dart';

/// The kinds of summary. The names are stored.
enum SummaryKind {
  /// One chapter of the text.
  chapter,

  /// Everything heard so far.
  storySoFar,

  /// A person.
  character,

  /// A place in the story.
  place,
}

/// What a summary is about.
final class SummarySubject {
  /// The text chapter [index].
  SummarySubject.chapter(int index) : this._(SummaryKind.chapter, '$index');

  /// The story so far.
  const SummarySubject.storySoFar() : this._(SummaryKind.storySoFar, '');

  /// The person [name].
  SummarySubject.character(String name)
    : this._(SummaryKind.character, NameQuery(name).key, name.trim());

  /// The place [name] in the story.
  SummarySubject.place(String name)
    : this._(SummaryKind.place, NameQuery(name).key, name.trim());

  const SummarySubject._(this.kind, this._key, [this.name]);

  /// The kind.
  final SummaryKind kind;

  /// The name as the user wrote it; null for a chapter and the story.
  final String? name;

  /// Equal for names that find the same text ("Dr. Bull", "dr bull").
  final String _key;

  /// The text chapter; null for the other kinds.
  int? get textChapter =>
      kind == SummaryKind.chapter ? int.tryParse(_key) : null;

  @override
  bool operator ==(Object other) =>
      other is SummarySubject && other.kind == kind && other._key == _key;

  @override
  int get hashCode => Object.hash(kind, _key);

  @override
  String toString() => 'SummarySubject(${kind.name})';
}

/// How far in the book a summary reaches.
final class SummaryPlace {
  /// Creates a place.
  const SummaryPlace({
    required this.audioChapter,
    required this.textChapter,
    required this.blockEnd,
  });

  /// The end of [section]; the last section of a plan is the furthest place
  /// heard.
  SummaryPlace.endOf(HeardSection section)
    : audioChapter = section.audioChapter,
      textChapter = section.textChapter,
      blockEnd = section.blocks.last.$2;

  /// The player's index of the audio chapter.
  final int audioChapter;

  /// The text chapter.
  final int textChapter;

  /// The first block of it that is not covered.
  final int blockEnd;

  /// Whether this lies later in the audiobook than [other].
  bool isAfter(SummaryPlace other) =>
      audioChapter > other.audioChapter ||
      audioChapter == other.audioChapter &&
          (textChapter > other.textChapter ||
              textChapter == other.textChapter && blockEnd > other.blockEnd);

  @override
  bool operator ==(Object other) =>
      other is SummaryPlace &&
      other.audioChapter == audioChapter &&
      other.textChapter == textChapter &&
      other.blockEnd == blockEnd;

  @override
  int get hashCode => Object.hash(audioChapter, textChapter, blockEnd);

  @override
  String toString() =>
      'SummaryPlace(audio $audioChapter, text $textChapter, block $blockEnd)';
}

/// What a summary is made from. One with another basis is outdated.
final class SummaryBasis {
  /// Creates the basis: the linked text's id, the place reached and the
  /// [fingerprintOf] the text used.
  const SummaryBasis({
    required this.textId,
    required this.reaches,
    required this.fingerprint,
  });

  /// The id of the companion text. Not stored: a summary goes with its text.
  final String textId;

  /// How far it reaches.
  final SummaryPlace reaches;

  /// See [fingerprintOf].
  final String fingerprint;

  /// The fingerprint of [parts]: the paragraphs a summary is made from, or
  /// the fingerprints of the chapters for the story so far. It changes with
  /// the text, with its matching and with every paragraph heard since.
  static String fingerprintOf(Iterable<String> parts) {
    final hash = _Fingerprint();
    parts.forEach(hash.add);
    return hash.end();
  }

  /// The same as [fingerprintOf], for the paragraphs of a chapter of any
  /// length, without holding up the screen.
  static Future<String> fingerprintOfText(Iterable<String> parts) async {
    final hash = _Fingerprint();
    final pace = Pace();
    for (final part in parts) {
      hash.add(part);
      await pace.giveWay();
    }
    return hash.end();
  }
}

final class _Fingerprint {
  late final Digest _digest;
  late final ByteConversionSink _sink = sha256.startChunkedConversion(
    ChunkedConversionSink.withCallback((d) => _digest = d.single),
  );

  void add(String part) {
    final bytes = utf8.encode(part);
    // With its length, so that paragraphs cannot run into each other.
    _sink
      ..add(utf8.encode('${bytes.length}:'))
      ..add(bytes);
  }

  String end() {
    _sink.close();
    return _digest.toString();
  }
}

/// A summary as a model wrote it.
final class MadeSummary {
  /// Creates it.
  const MadeSummary({required this.text, required this.model});

  /// The summary.
  final String text;

  /// The model that wrote it.
  final String model;
}

/// A summary with what its label needs.
final class BookSummary {
  /// Creates it.
  const BookSummary({
    required this.subject,
    required this.reaches,
    required this.fingerprint,
    required this.model,
    required this.text,
    required this.createdAt,
  });

  /// What it is about.
  final SummarySubject subject;

  /// How far it reaches.
  final SummaryPlace reaches;

  /// The fingerprint of the text it was made from.
  final String fingerprint;

  /// The model that wrote it.
  final String model;

  /// The summary.
  final String text;

  /// When it was made.
  final DateTime createdAt;

  /// Whether it still says what one made from [basis] would: the listener has
  /// not gone on (or back to the start) and the text and its matching are the
  /// same.
  bool isCurrent(SummaryBasis basis) =>
      reaches == basis.reaches && fingerprint == basis.fingerprint;

  @override
  String toString() => 'BookSummary(${subject.kind.name}, $reaches)';
}

/// Reads and writes `book_summaries`, `chapter_names` and `joined_names`.
final class SummaryStore {
  /// Creates the store. [clock] defaults to `DateTime.now`.
  SummaryStore(this._db, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final LibraryDatabase _db;
  final DateTime Function() _now;

  /// Every summary of [bookId], the newest first. One may be outdated, and
  /// after "Reset progress" one may reach further than the listener: check
  /// [BookSummary.isCurrent] or [BookSummary.reaches] before showing it.
  Future<List<BookSummary>> all(String bookId) => _guard('Reading', () async {
    final rows =
        await (_db.select(_db.bookSummaries)
              ..where((t) => t.bookId.equals(bookId))
              ..orderBy([
                (t) => OrderingTerm.desc(t.createdAt),
                (t) => OrderingTerm.asc(t.kind),
                (t) => OrderingTerm.asc(t.subject),
              ]))
            .get();
    return [for (final r in rows) _summary(r)];
  });

  /// The summary of [subject] in [bookId], outdated or not; null when there
  /// is none.
  Future<BookSummary?> read(String bookId, SummarySubject subject) =>
      _guard('Reading', () async {
        final row = await (_db.select(
          _db.bookSummaries,
        )..where((t) => _is(t, bookId, subject))).getSingleOrNull();
        return row == null ? null : _summary(row);
      });

  /// The stored summary of [subject] when it is current for [basis]; else, or
  /// when the user asked for a new one ([again]), what [make] gives, which
  /// takes the place of the stored one. When [make] throws, the stored one
  /// stays.
  ///
  /// A summary that is finished after its book or text was removed is
  /// returned and not stored. One whose [cancel] is cancelled before it is
  /// written is not stored either, and this fails with
  /// [AiServerFailure.cancelled].
  Future<BookSummary> obtain(
    String bookId,
    SummarySubject subject,
    SummaryBasis basis,
    Future<MadeSummary> Function() make, {
    bool again = false,
    CancelToken? cancel,
  }) async {
    if (!again) {
      final stored = await read(bookId, subject);
      if (stored != null && stored.isCurrent(basis)) return stored;
    }
    final made = await make();
    final ms = _now().millisecondsSinceEpoch;
    final summary = BookSummary(
      subject: subject,
      reaches: basis.reaches,
      fingerprint: basis.fingerprint,
      model: made.model,
      text: made.text,
      // Whole seconds, the precision Drift stores.
      createdAt: DateTime.fromMillisecondsSinceEpoch(ms - ms % 1000),
    );
    final stopped = await _guard(
      'Storing',
      () => _write(bookId, basis.textId, summary, cancel),
    );
    if (stopped) throw const AiServerException(AiServerFailure.cancelled);
    return summary;
  }

  /// Whether [textId] is still the text of [bookId].
  Future<bool> hasText(String bookId, String textId) =>
      _guard('Reading', () async => await _linked(bookId, textId) != null);

  Future<CompanionTextRow?> _linked(String bookId, String textId) =>
      (_db.select(_db.companionTexts)
            ..where((t) => t.id.equals(textId) & t.bookId.equals(bookId)))
          .getSingleOrNull();

  /// Removes the summary of [subject] in [bookId].
  Future<void> remove(String bookId, SummarySubject subject) => _guard(
    'Removing',
    () => (_db.delete(
      _db.bookSummaries,
    )..where((t) => _is(t, bookId, subject))).go(),
  );

  /// The names found in the chapters of [bookId]. One may be outdated, and
  /// after "Reset progress" one may come from a place beyond the listener:
  /// check [ChapterNames.reaches] and [ChapterNames.fingerprint] before using
  /// it.
  Future<List<ChapterNames>> chapterNames(String bookId) =>
      _guard('Reading', () async {
        final rows = await (_db.select(
          _db.chapterNameRows,
        )..where((t) => t.bookId.equals(bookId))).get();
        return [
          for (final r in rows)
            if (decodeParts(r.body) case final parts?)
              ChapterNames(
                reaches: SummaryPlace(
                  audioChapter: r.audioChapter,
                  textChapter: r.textChapter,
                  blockEnd: r.blockEnd,
                ),
                fingerprint: r.fingerprint,
                model: r.model,
                parts: parts,
              ),
        ];
      });

  /// The joined list of [bookId], or null. What is said at [chapterNames]
  /// holds for each of its chapters.
  Future<JoinedNames?> joinedNames(String bookId) =>
      _guard('Reading', () async {
        final row = await (_db.select(
          _db.joinedNameRows,
        )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
        return row == null
            ? null
            : decodeJoined(row.body, row.fingerprint, row.model);
      });

  /// Stores [names] of a chapter of the text [textId], in place of the older
  /// ones. Nothing is stored after the book or its text was removed, or when
  /// [cancel] came first; then this fails with [AiServerFailure.cancelled].
  Future<void> writeChapterNames(
    String bookId,
    String textId,
    ChapterNames names, {
    CancelToken? cancel,
  }) => _writeNames(
    bookId,
    textId,
    cancel,
    () => _db
        .into(_db.chapterNameRows)
        .insertOnConflictUpdate(
          ChapterNameRowsCompanion.insert(
            bookId: bookId,
            textChapter: names.reaches.textChapter,
            audioChapter: names.reaches.audioChapter,
            blockEnd: names.reaches.blockEnd,
            model: names.model,
            fingerprint: names.fingerprint,
            body: encodeParts(names.parts),
            createdAt: _now(),
          ),
        ),
  );

  /// Stores the list [joined] as [writeChapterNames] does.
  Future<void> writeJoinedNames(
    String bookId,
    String textId,
    JoinedNames joined, {
    CancelToken? cancel,
  }) => _writeNames(
    bookId,
    textId,
    cancel,
    () => _db
        .into(_db.joinedNameRows)
        .insertOnConflictUpdate(
          JoinedNameRowsCompanion.insert(
            bookId: bookId,
            model: joined.model,
            fingerprint: joinedFingerprint(joined.chapters),
            body: encodeJoined(joined),
            createdAt: _now(),
          ),
        ),
  );

  Future<void> _writeNames(
    String bookId,
    String textId,
    CancelToken? cancel,
    Future<void> Function() insert,
  ) async {
    var isStored = false;
    await _guard(
      'Storing',
      () => _ifLinked(bookId, textId, cancel, () async {
        await insert();
        isStored = true;
      }),
    );
    if (!isStored) throw const AiServerException(AiServerFailure.cancelled);
  }

  /// Runs [insert] when the text is still there. Whether [cancel] came first,
  /// so that nothing was written.
  Future<bool> _ifLinked(
    String bookId,
    String textId,
    CancelToken? cancel,
    Future<void> Function() insert,
  ) => _db.transaction(() async {
    final linked = await _linked(bookId, textId);
    if (cancel?.isCancelled ?? false) return true;
    if (linked != null) await insert();
    return false;
  });

  /// Whether [cancel] came first, so that nothing was written.
  Future<bool> _write(
    String bookId,
    String textId,
    BookSummary s,
    CancelToken? cancel,
  ) => _ifLinked(
    bookId,
    textId,
    cancel,
    () => _db
        .into(_db.bookSummaries)
        .insertOnConflictUpdate(
          BookSummariesCompanion.insert(
            bookId: bookId,
            kind: s.subject.kind.name,
            subject: s.subject._key,
            name: Value(s.subject.name),
            audioChapter: s.reaches.audioChapter,
            textChapter: s.reaches.textChapter,
            blockEnd: s.reaches.blockEnd,
            model: s.model,
            fingerprint: s.fingerprint,
            body: s.text,
            createdAt: s.createdAt,
          ),
        ),
  );

  static Expression<bool> _is(
    $BookSummariesTable t,
    String bookId,
    SummarySubject subject,
  ) =>
      t.bookId.equals(bookId) &
      t.kind.equals(subject.kind.name) &
      t.subject.equals(subject._key);

  static BookSummary _summary(BookSummaryRow r) => BookSummary(
    subject: SummarySubject._(
      SummaryKind.values.byName(r.kind),
      r.subject,
      r.name,
    ),
    reaches: SummaryPlace(
      audioChapter: r.audioChapter,
      textChapter: r.textChapter,
      blockEnd: r.blockEnd,
    ),
    fingerprint: r.fingerprint,
    model: r.model,
    text: r.body,
    createdAt: r.createdAt,
  );

  /// The text of a failed statement holds its values: a failure is thrown on
  /// without them.
  static Future<T> _guard<T>(String what, Future<T> Function() run) async {
    try {
      return await run();
    } on Object catch (e, stack) {
      Error.throwWithStackTrace(
        LibraryException(
          LibraryErrorKind.writeFailed,
          '$what a summary failed (${e.runtimeType}).',
        ),
        stack,
      );
    }
  }
}
