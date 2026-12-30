/// Bind several single-file books into one multi-part book, and unbind it
/// again (add-library task 3.6, spec "Create a bound book from several
/// files").
///
/// ## Decisions (the spec is silent on most of these)
///
/// * **Order and title.** Parts follow the order of the ids given (the
///   selection order). The title defaults to the first book's title.
/// * **Placement.** The bound book takes the place of the first selected
///   book in that book's folder; the other sources are removed and their
///   folders close up.
/// * **Only linked, single-file books bind.** A copied part lives under
///   `Books/<book id>/`, so joining it to another book would move a file on
///   disk, which this task does not do: such books are refused
///   ([BindRefusal.copiedPart]). A book that already has several parts is
///   refused ([BindRefusal.multiPart]) because unbinding could not tell the
///   groups apart.
/// * **Author, cover.** The first non-blank author and the first cover among
///   the sources. Source label, source URL and content hash are not carried
///   (they describe one file); the user-edit flags of author and cover are
///   the union of the sources' flags.
/// * **Other details** (narrators, series, description, ...). All from the
///   first source that has any, so two editions never mix.
/// * **Chapters.** Every source chapter moves to the bound timeline shifted
///   by the durations before it. No chapter is invented for a source that
///   had none.
/// * **Progress on bind.** The bound position is the end of the listening
///   done so far: the furthest source with progress (finished counts as its
///   end). All finished means finished. Last played is the latest of the
///   sources. Nothing is lost: every source's own progress, details and ids
///   are remembered (settings key `book.<id>.bound`) for unbind.
/// * **Played audio** moves with the timeline, both ways. The bound book was
///   asked about earlier listening when every source with progress was; the
///   answer of a bound book goes to all its parts. Summaries are not kept.
/// * **Bookmarks.** Move with their positions shifted into the bound book
///   (through the features' timeline hook), keeping their ids and notes.
/// * **Unbind.** Parts return in order, in the bound book's place, with the
///   remembered ids, titles, authors, covers, added times and progress. If
///   the bound book was listened to after binding, parts before the current
///   position are marked finished, the current part gets the offset, later
///   parts keep their remembered progress. Bookmarks go to the part that
///   holds their position. A bound book without the memory (a restored
///   backup) splits with titles from the file names and the bound author
///   and cover on every part.
/// * **Playing.** A book in [LibraryBinder.playingBookIds] is refused
///   ([BindRefusal.bookPlaying]); the player owns the book id.
library;

import 'dart:convert';
import 'dart:math' show max, min;

import 'package:drift/drift.dart';

import '../../src/summaries/played_audio.dart';
import '../availability/book_availability.dart';
import '../book_metadata.dart';
import '../db/book_detail_rows.dart';
import '../db/library_database.dart';
import '../db/library_feature.dart';
import '../db/played_rows.dart';
import '../db/tables.dart';
import '../drift_library_repository.dart';
import '../library_repository.dart';
import '../models.dart';
import '../normalize.dart';

/// Why a bind was refused. Nothing was changed.
enum BindRefusal {
  /// Fewer than two distinct books were given.
  tooFewBooks,

  /// An id is unknown or is a folder.
  notFound,

  /// A book has more than one part.
  multiPart,

  /// A book has no file.
  noFiles,

  /// A book's part is copied into Golpo's storage (binding would move files).
  copiedPart,

  /// A file of a book is missing.
  fileMissing,

  /// A book is being played.
  bookPlaying,

  /// The given title is empty or too long.
  invalidTitle,
}

/// Why an unbind was refused. Nothing was changed.
enum UnbindRefusal {
  /// The id is unknown or is a folder.
  notFound,

  /// The book has fewer than two parts.
  notBound,

  /// The book is being played.
  bookPlaying,
}

/// The result of [LibraryBinder.bind]: the new book or a refusal.
final class BindOutcome {
  const BindOutcome._(this.book, this.refusal);
  const BindOutcome.done(LibraryBook book) : this._(book, null);
  const BindOutcome.refused(BindRefusal refusal) : this._(null, refusal);

  /// The bound book, null when refused.
  final LibraryBook? book;

  /// Why it was refused, null when done.
  final BindRefusal? refusal;

  bool get isDone => book != null;
}

/// The result of [LibraryBinder.unbind]: the books in part order or a
/// refusal.
final class UnbindOutcome {
  const UnbindOutcome._(this.books, this.refusal);
  const UnbindOutcome.done(List<LibraryBook> books) : this._(books, null);
  const UnbindOutcome.refused(UnbindRefusal refusal)
    : this._(const [], refusal);

  /// The separate books, in part order.
  final List<LibraryBook> books;

  /// Why it was refused, null when done.
  final UnbindRefusal? refusal;

  bool get isDone => refusal == null;
}

/// Binds and unbinds books on a [LibraryDatabase].
class LibraryBinder {
  LibraryBinder(
    this._db, {
    this._features,
    IdGenerator? idGenerator,
    DateTime Function()? clock,
    this.playingBookIds,
    this.checkAvailability,
  }) : _newId = idGenerator ?? generateUuidV4,
       _now = clock ?? DateTime.now;

  final LibraryDatabase _db;
  final LibraryFeatureRegistry? _features;
  final IdGenerator _newId;
  final DateTime Function() _now;

  /// Ids of the books being played right now; those are refused.
  final Set<String> Function()? playingBookIds;

  /// Checks one book's files (for example `LibraryAvailability.checkBook`);
  /// a book that is not fully available is refused. Not checked when null.
  final Future<BookAvailability?> Function(String bookId)? checkAvailability;

  static String _boundKey(String id) => 'book.$id.bound';
  static String _editedKey(String id) => 'book.$id.edited';

  /// The title bind proposes: the first book's title, or null when the first
  /// id is not a book.
  Future<String?> proposedTitle(List<String> bookIds) async {
    if (bookIds.isEmpty) return null;
    final row = await _item(bookIds.first);
    return row == null || row.kind != ItemKind.book ? null : row.title;
  }

  Future<Item?> _item(String id) =>
      (_db.select(_db.items)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<BookPart>> _parts(String bookId) =>
      (_db.select(_db.bookParts)
            ..where((t) => t.bookId.equals(bookId))
            ..orderBy([(t) => OrderingTerm.asc(t.partIndex)]))
          .get();

  Future<List<Chapter>> _chapters(String bookId) =>
      (_db.select(_db.chapters)
            ..where((t) => t.bookId.equals(bookId))
            ..orderBy([(t) => OrderingTerm.asc(t.chapterIndex)]))
          .get();

  Future<ProgressData?> _progress(String bookId) => (_db.select(
    _db.progress,
  )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();

  Future<Set<String>> _edited(String id) async {
    final rows = await _db
        .customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: [Variable.withString(_editedKey(id))],
          readsFrom: {_db.settings},
        )
        .get();
    if (rows.isEmpty) return {};
    return rows.first
        .read<String>('value')
        .split(',')
        .where((e) => e.isNotEmpty)
        .toSet();
  }

  Future<void> _setting(String key, String? value) => value == null
      ? _db.customStatement('DELETE FROM settings WHERE key = ?', [key])
      : _db.customStatement(
          'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
          [key, value],
        );

  Future<List<StoredBookDetail>> _details(String id) async =>
      (await readBookDetailRows(_db, id)).values.toList();

  Future<void> _writeDetails(String id, List<StoredBookDetail> details) async {
    for (final d in details) {
      await writeBookDetailRow(_db, id, d);
    }
  }

  /// [details] without the sources of author and cover, which belong to the
  /// values of one book.
  static List<StoredBookDetail> _ownDetails(List<StoredBookDetail> details) => [
    for (final d in details)
      if (d.field != MissingDetail.author && d.field != MissingDetail.cover) d,
  ];

  /// Returns the refusal, or null when [ids] may be bound.
  Future<BindRefusal?> _validate(List<String> ids) async {
    if (ids.length < 2) return BindRefusal.tooFewBooks;
    final playing = playingBookIds?.call() ?? const <String>{};
    for (final id in ids) {
      final row = await _item(id);
      if (row == null || row.kind != ItemKind.book) return BindRefusal.notFound;
    }
    if (ids.any(playing.contains)) return BindRefusal.bookPlaying;
    for (final id in ids) {
      final parts = await _parts(id);
      if (parts.isEmpty) return BindRefusal.noFiles;
      if (parts.length > 1) return BindRefusal.multiPart;
      if (parts.single.documentUri == null) return BindRefusal.copiedPart;
    }
    return null;
  }

  /// Binds [bookIds] (at least two, in the order they should play) into one
  /// book titled [title] (default: the first book's title). One transaction.
  Future<BindOutcome> bind(List<String> bookIds, {String? title}) async {
    final ids = bookIds.toSet().toList();
    final early = await _validate(ids);
    if (early != null) return BindOutcome.refused(early);
    final check = checkAvailability;
    if (check != null) {
      for (final id in ids) {
        final a = await check(id);
        if (a != null && !a.isAvailable) {
          return const BindOutcome.refused(BindRefusal.fileMissing);
        }
      }
    }
    return _db.transaction(() async {
      final refusal = await _validate(ids);
      if (refusal != null) return BindOutcome.refused(refusal);
      final sources = [for (final id in ids) (await _item(id))!];
      final given = title?.trim();
      final bindTitle = given ?? sources.first.title;
      if (bindTitle.isEmpty || bindTitle.runes.length > maxBookTitleLength) {
        return const BindOutcome.refused(BindRefusal.invalidTitle);
      }

      final newId = _newId();
      final parentId = sources.first.parentId;
      final parts = [for (final id in ids) (await _parts(id)).single];
      final progress = [for (final id in ids) await _progress(id)];
      final edited = [for (final id in ids) await _edited(id)];
      final details = [for (final id in ids) await _details(id)];
      final heardBefore = [
        for (final id in ids) await readHeardBefore(_db, id),
      ];
      final offsets = <int>[];
      var total = 0;
      for (final p in parts) {
        offsets.add(total);
        total += p.durationMs;
      }

      String? author;
      String? cover;
      for (final s in sources) {
        if (author == null && (s.author?.trim().isNotEmpty ?? false)) {
          author = s.author;
        }
        cover ??= s.coverPath;
      }
      await _db
          .into(_db.items)
          .insert(
            ItemsCompanion.insert(
              id: newId,
              kind: ItemKind.book,
              title: bindTitle,
              addedAt: _timestamp(),
              parentId: Value(parentId),
              titleNormalized: Value(normalizeTitle(bindTitle)),
              author: Value(author),
              coverPath: Value(cover),
            ),
          );
      await _writeDetails(
        newId,
        details
            .map(_ownDetails)
            .firstWhere((d) => d.isNotEmpty, orElse: () => const []),
      );

      // Files and chapters move with their ids.
      var chapterIndex = 0;
      for (var i = 0; i < ids.length; i++) {
        await (_db.update(
          _db.bookParts,
        )..where((t) => t.id.equals(parts[i].id))).write(
          BookPartsCompanion(bookId: Value(newId), partIndex: Value(i)),
        );
        for (final c in await _chapters(ids[i])) {
          await (_db.update(
            _db.chapters,
          )..where((t) => t.id.equals(c.id))).write(
            ChaptersCompanion(
              bookId: Value(newId),
              chapterIndex: Value(chapterIndex++),
              startMs: Value(c.startMs + offsets[i]),
              endMs: Value(c.endMs + offsets[i]),
            ),
          );
        }
        await _movePlayed(
          from: ids[i],
          to: newId,
          startMs: 0,
          endMs: parts[i].durationMs > 0 ? parts[i].durationMs : null,
          offsetMs: offsets[i],
        );
        await _features?.runTimelineMoved(
          _db,
          TimelineMove(
            fromBookId: ids[i],
            toBookId: newId,
            fromStartMs: 0,
            fromEndMs: null,
            offsetMs: offsets[i],
          ),
        );
      }

      // Progress.
      final bound = _boundProgress(progress, parts, offsets, total);
      if (bound != null) {
        await _db
            .into(_db.progress)
            .insert(
              ProgressCompanion.insert(
                bookId: newId,
                positionMs: Value(bound.positionMs),
                finished: Value(bound.finished),
                lastPauseAt: Value(bound.lastPauseAt),
                speed: Value(bound.speed),
                lastPlayedAt: Value(bound.lastPlayedAt),
              ),
            );
      }

      final answers = [
        for (var i = 0; i < ids.length; i++)
          if ((progress[i]?.positionMs ?? 0) > 0) heardBefore[i],
      ];
      if (answers.isNotEmpty && !answers.contains(null)) {
        await writeHeardBefore(_db, newId, !answers.contains(false));
      }

      // Remember each source for unbind.
      final memory = {
        'boundPositionMs': bound?.positionMs ?? 0,
        'boundFinished': bound?.finished ?? false,
        'parts': [
          for (var i = 0; i < ids.length; i++)
            {
              'partId': parts[i].id,
              'bookId': ids[i],
              'title': sources[i].title,
              'author': sources[i].author,
              'coverPath': sources[i].coverPath,
              'sourceId': sources[i].sourceId,
              'sourceUrl': sources[i].sourceUrl,
              'contentHash': sources[i].contentHash,
              'addedAtMs': sources[i].addedAt.millisecondsSinceEpoch,
              'edited': edited[i].toList(),
              'details': [
                for (final d in details[i])
                  {
                    'field': d.field.name,
                    'text': d.text,
                    'origin': d.source.origin.name,
                    'pluginId': d.source.pluginId,
                  },
              ],
              if (progress[i] != null) 'progress': _progressJson(progress[i]!),
              'heardBefore': ?heardBefore[i],
            },
        ],
      };
      await _setting(_boundKey(newId), jsonEncode(memory));
      final union = {for (final e in edited) ...e};
      if (union.isNotEmpty) await _setting(_editedKey(newId), union.join(','));

      // Place the bound book where the first source was, then remove them.
      final siblings = await _children(parentId);
      final firstIndex = siblings.indexOf(ids.first);
      final order = <String>[];
      for (var i = 0; i < siblings.length; i++) {
        if (i == firstIndex) order.add(newId);
        if (ids.contains(siblings[i]) || siblings[i] == newId) continue;
        order.add(siblings[i]);
      }
      if (firstIndex < 0) order.add(newId);
      final otherParents = {for (final s in sources) s.parentId}
        ..remove(parentId);
      for (final id in ids) {
        await (_db.delete(_db.items)..where((t) => t.id.equals(id))).go();
        await _setting(_editedKey(id), null);
        await _setting(_boundKey(id), null);
      }
      await _writeOrder(order);
      for (final p in otherParents) {
        await _writeOrder(await _children(p));
      }
      final row = (await _item(newId))!;
      return BindOutcome.done(_book(row, true));
    });
  }

  /// Splits the bound book [bookId] back into one book per part. One
  /// transaction.
  Future<UnbindOutcome> unbind(String bookId) => _db.transaction(() async {
    final bound = await _item(bookId);
    if (bound == null || bound.kind != ItemKind.book) {
      return const UnbindOutcome.refused(UnbindRefusal.notFound);
    }
    final parts = await _parts(bookId);
    if (parts.length < 2) {
      return const UnbindOutcome.refused(UnbindRefusal.notBound);
    }
    if ((playingBookIds?.call() ?? const <String>{}).contains(bookId)) {
      return const UnbindOutcome.refused(UnbindRefusal.bookPlaying);
    }
    final memory = await _memory(bookId);
    final remembered = <String, Map<String, Object?>>{
      for (final m in memory?.parts ?? const <Map<String, Object?>>[])
        m['partId']! as String: m,
    };
    final starts = <int>[];
    var total = 0;
    for (final p in parts) {
      starts.add(total);
      total += p.durationMs;
    }
    final current = await _progress(bookId);
    final position = current?.positionMs ?? 0;
    final finished = current?.finished ?? false;
    final unchanged =
        memory != null &&
        position == memory.positionMs &&
        finished == memory.finished;
    var currentPart = 0;
    for (var i = 0; i < parts.length; i++) {
      if (starts[i] <= position) currentPart = i;
    }
    if (position >= total && total > 0) currentPart = parts.length - 1;
    // A zero-length part cannot hold the position; step to the next real one.
    while (currentPart < parts.length - 1 &&
        parts[currentPart].durationMs == 0 &&
        position >= starts[currentPart]) {
      currentPart++;
    }

    final chapters = await _chapters(bookId);
    final boundHeardBefore = await readHeardBefore(_db, bookId);
    final boundDetails = _ownDetails(await _details(bookId));
    final created = <String>[];
    final books = <LibraryBook>[];
    final usedIds = <String>{};
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      final m = remembered[part.id];
      var id = m?['bookId'] as String?;
      if (id == null || usedIds.contains(id) || await _item(id) != null) {
        id = _newId();
      }
      usedIds.add(id);
      created.add(id);
      final title = (m?['title'] as String?) ?? _titleFromFile(part, i);
      await _db
          .into(_db.items)
          .insert(
            ItemsCompanion.insert(
              id: id,
              kind: ItemKind.book,
              title: title,
              addedAt: m == null
                  ? bound.addedAt
                  : DateTime.fromMillisecondsSinceEpoch(m['addedAtMs']! as int),
              parentId: Value(bound.parentId),
              titleNormalized: Value(normalizeTitle(title)),
              author: Value(m == null ? bound.author : m['author'] as String?),
              coverPath: Value(
                m == null ? bound.coverPath : m['coverPath'] as String?,
              ),
              sourceId: Value(m?['sourceId'] as String?),
              sourceUrl: Value(m?['sourceUrl'] as String?),
              contentHash: Value(m?['contentHash'] as String?),
            ),
          );
      await (_db.update(
        _db.bookParts,
      )..where((t) => t.id.equals(part.id))).write(
        BookPartsCompanion(bookId: Value(id), partIndex: const Value(0)),
      );
      final end = i == parts.length - 1 ? null : starts[i] + part.durationMs;
      var n = 0;
      for (final c in chapters) {
        final inPart =
            c.startMs >= starts[i] && (end == null || c.startMs < end);
        if (!inPart) continue;
        final limit = part.durationMs > 0 ? part.durationMs : null;
        var e = c.endMs - starts[i];
        if (limit != null && e > limit) e = limit;
        await (_db.update(_db.chapters)..where((t) => t.id.equals(c.id))).write(
          ChaptersCompanion(
            bookId: Value(id),
            chapterIndex: Value(n++),
            startMs: Value(c.startMs - starts[i]),
            endMs: Value(e),
          ),
        );
      }
      await _movePlayed(
        from: bookId,
        to: id,
        startMs: starts[i],
        endMs: end,
        offsetMs: -starts[i],
      );
      await writeHeardBefore(
        _db,
        id,
        boundHeardBefore ?? m?['heardBefore'] as bool?,
      );
      await _features?.runTimelineMoved(
        _db,
        TimelineMove(
          fromBookId: bookId,
          toBookId: id,
          fromStartMs: starts[i],
          fromEndMs: end,
          offsetMs: -starts[i],
        ),
      );
      final edited = {
        for (final e in (m?['edited'] as List<Object?>?) ?? const [])
          e! as String,
      };
      if (edited.isNotEmpty) await _setting(_editedKey(id), edited.join(','));
      await _writeDetails(
        id,
        // Memory of a bind made before details existed has none.
        m == null ? boundDetails : _rememberedDetails(m['details']),
      );

      final rememberedProgress = m?['progress'] as Map<String, Object?>?;
      _PartProgress? p;
      if (unchanged) {
        p = rememberedProgress == null
            ? null
            : _PartProgress.fromJson(rememberedProgress);
      } else if (finished) {
        p = _PartProgress(
          positionMs: part.durationMs,
          finished: true,
          lastPauseAt: current?.lastPauseAt,
          speed: current?.speed,
          lastPlayedAt: current?.lastPlayedAt,
        );
      } else if (i < currentPart) {
        p = _PartProgress(
          positionMs: part.durationMs,
          finished: true,
          speed: current?.speed,
          lastPlayedAt: current?.lastPlayedAt,
        );
      } else if (i == currentPart) {
        p = _PartProgress(
          positionMs: (position - starts[i]).clamp(
            0,
            part.durationMs > 0 ? part.durationMs : position - starts[i],
          ),
          lastPauseAt: current?.lastPauseAt,
          speed: current?.speed,
          lastPlayedAt: current?.lastPlayedAt,
        );
      } else {
        p = rememberedProgress == null
            ? null
            : _PartProgress.fromJson(rememberedProgress);
      }
      if (p != null) {
        await _db
            .into(_db.progress)
            .insert(
              ProgressCompanion.insert(
                bookId: id,
                positionMs: Value(p.positionMs),
                finished: Value(p.finished),
                positionBeforeFinishMs: Value(p.positionBeforeFinishMs),
                lastPauseAt: Value(p.lastPauseAt),
                speed: Value(p.speed),
                lastPlayedAt: Value(p.lastPlayedAt),
              ),
            );
      }
    }

    final siblings = await _children(bound.parentId);
    final order = <String>[];
    for (final s in siblings) {
      if (s == bookId) {
        order.addAll(created);
      } else if (!created.contains(s)) {
        order.add(s);
      }
    }
    // Leftovers (bookmarks past the end, chapters) cascade with the book.
    await (_db.delete(_db.items)..where((t) => t.id.equals(bookId))).go();
    await _setting(_editedKey(bookId), null);
    await _setting(_boundKey(bookId), null);
    await _writeOrder(order);
    for (final id in created) {
      books.add(_book((await _item(id))!, true));
    }
    return UnbindOutcome.done(books);
  });

  /// Gives [to] what was played of [from] between [startMs] and [endMs].
  Future<void> _movePlayed({
    required String from,
    required String to,
    required int startMs,
    required int? endMs,
    required int offsetMs,
  }) async => addPlayedRows(_db, to, [
    for (final s in await readPlayedRows(_db, from))
      PlayedSpan(
        max(s.startMs, startMs) + offsetMs,
        (endMs == null ? s.endMs : min(s.endMs, endMs)) + offsetMs,
      ),
  ]);

  static List<StoredBookDetail> _rememberedDetails(Object? json) {
    final fields = MissingDetail.values.asNameMap();
    return [
      if (json is List<Object?>)
        for (final d in json)
          if (d is Map<String, Object?>)
            if (fields[d['field']] case final field?)
              if (detailSourceOf(d['origin'], d['pluginId']) case final source?)
                StoredBookDetail(field, d['text'] as String?, source),
    ];
  }

  DateTime _timestamp() {
    final ms = _now().millisecondsSinceEpoch;
    return DateTime.fromMillisecondsSinceEpoch(ms - ms % 1000);
  }

  Future<List<String>> _children(String? parentId) async {
    final q = _db.select(_db.items)
      ..where(
        (t) => parentId == null
            ? t.parentId.isNull()
            : t.parentId.equals(parentId),
      )
      ..orderBy([
        (t) => OrderingTerm.asc(t.sortOrder),
        (t) => OrderingTerm.asc(t.id),
      ]);
    return [for (final r in await q.get()) r.id];
  }

  Future<void> _writeOrder(List<String> ordered) async {
    for (var i = 0; i < ordered.length; i++) {
      await (_db.update(_db.items)..where((t) => t.id.equals(ordered[i])))
          .write(ItemsCompanion(sortOrder: Value(i)));
    }
  }

  LibraryBook _book(Item row, bool linked) => LibraryBook(
    id: row.id,
    parentId: row.parentId,
    sortOrder: row.sortOrder,
    title: row.title,
    addedAt: row.addedAt,
    author: row.author,
    coverPath: row.coverPath,
    sourceId: row.sourceId,
    sourceUrl: row.sourceUrl,
    contentHash: row.contentHash,
    isLinked: linked,
  );

  String _titleFromFile(BookPart part, int index) {
    final name = (part.displayName ?? part.relativePath).split('/').last;
    final dot = name.lastIndexOf('.');
    final base = (dot > 0 ? name.substring(0, dot) : name).trim();
    return base.isEmpty ? 'Part ${index + 1}' : base;
  }

  _PartProgress? _boundProgress(
    List<ProgressData?> progress,
    List<BookPart> parts,
    List<int> offsets,
    int total,
  ) {
    if (progress.every((p) => p == null)) return null;
    var active = -1;
    for (var i = 0; i < progress.length; i++) {
      final p = progress[i];
      if (p != null && (p.finished || p.positionMs > 0)) active = i;
    }
    final allFinished = progress.every((p) => p != null && p.finished);
    var position = 0;
    if (allFinished) {
      position = total;
    } else if (active >= 0) {
      final p = progress[active]!;
      final dur = parts[active].durationMs;
      position =
          offsets[active] +
          (p.finished
              ? dur
              : p.positionMs.clamp(0, dur > 0 ? dur : p.positionMs));
    }
    DateTime? latest;
    for (final p in progress) {
      final t = p?.lastPlayedAt;
      if (t != null && (latest == null || t.isAfter(latest))) latest = t;
    }
    final from = active >= 0 ? progress[active] : null;
    double? speed = from?.speed;
    for (final p in progress) {
      speed ??= p?.speed;
    }
    return _PartProgress(
      positionMs: position,
      finished: allFinished,
      lastPauseAt: from?.lastPauseAt,
      speed: speed,
      lastPlayedAt: latest,
    );
  }

  Map<String, Object?> _progressJson(ProgressData p) => {
    'positionMs': p.positionMs,
    'finished': p.finished,
    'before': p.positionBeforeFinishMs,
    'pauseMs': p.lastPauseAt?.millisecondsSinceEpoch,
    'speed': p.speed,
    'playedMs': p.lastPlayedAt?.millisecondsSinceEpoch,
  };

  Future<_Memory?> _memory(String bookId) async {
    final rows = await _db
        .customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: [Variable.withString(_boundKey(bookId))],
          readsFrom: {_db.settings},
        )
        .get();
    if (rows.isEmpty) return null;
    try {
      final json =
          jsonDecode(rows.first.read<String>('value')) as Map<String, Object?>;
      return _Memory(
        positionMs: json['boundPositionMs']! as int,
        finished: json['boundFinished']! as bool,
        parts: [
          for (final p in json['parts']! as List<Object?>)
            p! as Map<String, Object?>,
        ],
      );
    } on Object {
      return null;
    }
  }
}

final class _Memory {
  const _Memory({
    required this.positionMs,
    required this.finished,
    required this.parts,
  });
  final int positionMs;
  final bool finished;
  final List<Map<String, Object?>> parts;
}

final class _PartProgress {
  const _PartProgress({
    required this.positionMs,
    this.finished = false,
    this.positionBeforeFinishMs,
    this.lastPauseAt,
    this.speed,
    this.lastPlayedAt,
  });

  factory _PartProgress.fromJson(Map<String, Object?> j) {
    DateTime? at(Object? ms) =>
        ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int);
    return _PartProgress(
      positionMs: j['positionMs']! as int,
      finished: j['finished']! as bool,
      positionBeforeFinishMs: j['before'] as int?,
      lastPauseAt: at(j['pauseMs']),
      speed: (j['speed'] as num?)?.toDouble(),
      lastPlayedAt: at(j['playedMs']),
    );
  }

  final int positionMs;
  final bool finished;
  final int? positionBeforeFinishMs;
  final DateTime? lastPauseAt;
  final double? speed;
  final DateTime? lastPlayedAt;
}
