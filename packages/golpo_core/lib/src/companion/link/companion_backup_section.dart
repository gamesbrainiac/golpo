/// The optional `companionTexts` backup section (add-companion-texts task
/// 1.11, design D12).
///
/// **Document (version 1).** `{"texts": [...], "books": [...]}`
///
/// * `texts`: every `companion_texts` row, linked or not, without bytes:
///   `id, format, title, authors, language, sourceKind, pluginId,
///   pluginItemId, size, sha256, convertedVersion, wholeBookEstimate,
///   importedAtMs`, plus `book` (`{id, hash}` of the linked audiobook or
///   null) and `preservedFor` (the audiobooks whose rows were kept when the
///   text was unlinked with Keep file, task 1.26).
/// * `books`: per audiobook (`{id, hash, matches, corrections, position}`):
///   the MANUAL match rows (automatic ones are recomputed from the text, so
///   they are not exported), the correction points and the reading
///   position. A book appears only when it has some of them. A correction
///   is `{audioChapterId, audioMs, textBlock, wordOffset, createdAtMs}` with
///   the chapter id the audio chapter index as a decimal string; the list is
///   optional (an older backup has none). On restore invalid points are
///   dropped, the rest is made strictly monotonic and capped per chapter
///   (newest wins), and a chapter that already has points here keeps them.
///
/// Audiobooks are named by id and by the content hash the library section
/// carries (the backup restores books under their backup ids); a hash that
/// disagrees with the restored book drops the entry.
///
/// **Marker ownership.** The `settings` key `companion.preserved.<book>` is
/// owned by THIS section: the core settings section neither exports nor
/// restores it (`isBackupSettingExcluded`), so whatever order the sections
/// are restored in, a marker exists only together with the rows it vouches
/// for, and rows of an unlinked text come back only with their marker.
///
/// **Restore.** Only books this import wrote are touched. A text row that
/// is restored has no file (state "file missing": the row exists, its
/// `Texts/<id>` folder does not; the start-up sweep only removes folders
/// without rows, so it never touches such a row). A text id the library
/// already holds keeps its own row (the library wins); it is only linked
/// when it is unlinked and the restored book has no text. Rows are added
/// with insert-or-ignore, so a second import changes nothing. Entries that
/// are malformed, over a limit or about a book this import did not write
/// are left out and counted in one note. A document of the wrong shape, or
/// over the count limits, fails this section alone.
library;

import 'package:drift/drift.dart';

import '../../../library/backup/backup_section.dart';
import '../../../library/db/library_database.dart';
import '../../../library/db/library_feature.dart';
import '../ingest/limits.dart';
import '../position/correction_points.dart';
import 'link_types.dart' show TextCorrectionPoint;
import 'preserved_book_data.dart';

/// Id of the section.
const String companionTextsBackupSectionId = 'companionTexts';

final _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final _sha = RegExp(r'^[0-9a-f]{64}$');

/// The `companionTexts` section over [database] (a function: the registry
/// exists before the database does).
BackupSection companionTextsBackupSection(
  LibraryDatabase Function() database,
) => FunctionBackupSection(
  id: companionTextsBackupSectionId,
  version: 1,
  export: (_) => _export(database()),
  restore: _restore,
);

Future<BackupSectionExport> _export(LibraryDatabase db) async {
  final hashes = <String, String?>{
    for (final i in await db.select(db.items).get()) i.id: i.contentHash,
  };
  Map<String, Object?>? ref(String? id) =>
      id == null ? null : {'id': id, 'hash': hashes[id]};

  final preserved = <String, List<String>>{};
  final markers = await (db.select(
    db.settings,
  )..where((t) => t.key.like('$preservedMarkerPrefix%'))).get();
  for (final m in markers) {
    final book = m.key.substring(preservedMarkerPrefix.length);
    if (hashes.containsKey(book)) {
      (preserved[m.value] ??= []).add(book);
    }
  }

  final texts = await (db.select(
    db.companionTexts,
  )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
  final out = <Object?>[
    for (final t in texts)
      {
        'id': t.id,
        'format': t.format,
        'title': t.title,
        'authors': t.authors,
        'language': t.language,
        'sourceKind': t.sourceKind,
        'pluginId': t.pluginId,
        'pluginItemId': t.pluginItemId,
        'size': t.size,
        'sha256': t.sha256,
        'convertedVersion': t.convertedVersion,
        'wholeBookEstimate': t.wholeBookEstimate,
        'importedAtMs': t.importedAt.toUtc().millisecondsSinceEpoch,
        'book': ref(t.bookId),
        'preservedFor': [
          for (final b in (preserved[t.id] ?? <String>[])..sort()) ref(b),
        ],
      },
  ];

  final matches = <String, List<Object?>>{};
  for (final m
      in await (db.select(db.textChapterMatches)
            ..where((t) => t.origin.equals('manual'))
            ..orderBy([
              (t) => OrderingTerm.asc(t.bookId),
              (t) => OrderingTerm.asc(t.audioChapterIndex),
            ]))
          .get()) {
    (matches[m.bookId] ??= []).add({
      'audioChapterIndex': m.audioChapterIndex,
      'textChapterIndex': m.textChapterIndex,
      'confidence': m.confidence,
    });
  }
  final corrections = <String, List<Object?>>{};
  for (final c
      in await (db.select(db.textCorrectionPoints)..orderBy([
            (t) => OrderingTerm.asc(t.bookId),
            (t) => OrderingTerm.asc(t.audioChapterId),
            (t) => OrderingTerm.asc(t.audioMs),
          ]))
          .get()) {
    (corrections[c.bookId] ??= []).add({
      'audioChapterId': c.audioChapterId,
      'audioMs': c.audioMs,
      'textBlock': c.textBlock,
      'wordOffset': c.wordOffset,
      'createdAtMs': c.createdAt.toUtc().millisecondsSinceEpoch,
    });
  }
  final positions = <String, Object?>{
    for (final p in await db.select(db.textReadingPositions).get())
      p.bookId: {
        'textChapter': p.textChapter,
        'blockIndex': p.blockIndex,
        'charOffset': p.charOffset,
        'updatedAtMs': p.updatedAt.toUtc().millisecondsSinceEpoch,
      },
  };
  final bookIds = {...matches.keys, ...corrections.keys, ...positions.keys}
    ..removeWhere((b) => !hashes.containsKey(b));
  final books = <Object?>[
    for (final b in bookIds.toList()..sort())
      {
        'id': b,
        'hash': hashes[b],
        'matches': matches[b] ?? const [],
        'corrections': corrections[b] ?? const [],
        'position': positions[b],
      },
  ];
  return BackupSectionExport({'texts': out, 'books': books});
}

int? _int(Object? v, {int min = 0, int max = 1 << 50}) =>
    v is int && v >= min && v <= max ? v : null;

String? _str(Object? v, {bool empty = false}) =>
    v is String &&
        (empty || v.isNotEmpty) &&
        v.length <= CompanionTextLimits.maxBackupStringLength
    ? v
    : null;

/// A `{id, hash}` reference; null when malformed.
({String id, String? hash})? _ref(Object? v) {
  if (v is! Map) return null;
  final id = _str(v['id']);
  final hash = v['hash'];
  if (id == null || (hash != null && _str(hash) == null)) return null;
  return (id: id, hash: hash as String?);
}

final class _Text {
  _Text(this.entry, this.row, this.book, this.preservedFor);
  final Map<Object?, Object?> entry;
  final CompanionTextsCompanion row;
  final ({String id, String? hash})? book;
  final List<({String id, String? hash})> preservedFor;
}

_Text? _parseText(Object? e) {
  if (e is! Map) return null;
  final id = e['id'];
  final format = e['format'];
  final source = e['sourceKind'];
  final title = _str(e['title'], empty: true);
  final authors = _str(e['authors'], empty: true);
  final size = _int(e['size'], max: CompanionTextLimits.maxFileBytes);
  final sha = e['sha256'];
  final version = _int(e['convertedVersion'], max: 1 << 20);
  final at = _int(e['importedAtMs']);
  final whole = e['wholeBookEstimate'];
  final language = e['language'];
  final pluginId = e['pluginId'];
  final itemId = e['pluginItemId'];
  if (id is! String ||
      !_safeId.hasMatch(id) ||
      (format != 'epub' && format != 'mobi' && format != 'txt') ||
      (source != 'device' && source != 'plugin') ||
      title == null ||
      authors == null ||
      size == null ||
      sha is! String ||
      !_sha.hasMatch(sha) ||
      version == null ||
      at == null ||
      whole is! bool ||
      (language != null && _str(language) == null) ||
      (pluginId != null && _str(pluginId) == null) ||
      (itemId != null && _str(itemId) == null) ||
      (source == 'plugin' && (pluginId == null || itemId == null))) {
    return null;
  }
  final bookRaw = e['book'];
  final book = bookRaw == null ? null : _ref(bookRaw);
  if (bookRaw != null && book == null) return null;
  final pf = e['preservedFor'];
  final preserved = <({String id, String? hash})>[];
  if (pf != null) {
    if (pf is! List || pf.length > CompanionTextLimits.maxBackupBooks) {
      return null;
    }
    for (final p in pf) {
      final r = _ref(p);
      if (r == null) return null;
      preserved.add(r);
    }
  }
  return _Text(
    e,
    CompanionTextsCompanion.insert(
      id: id,
      format: format as String,
      title: title,
      authors: Value(authors),
      language: Value(language as String?),
      sourceKind: source as String,
      pluginId: Value(source == 'plugin' ? pluginId as String? : null),
      pluginItemId: Value(source == 'plugin' ? itemId as String? : null),
      size: size,
      sha256: sha,
      convertedVersion: version,
      wholeBookEstimate: Value(whole),
      importedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    ),
    book,
    preserved,
  );
}

Future<void> _restore(
  BackupSectionImport data,
  BackupRestoreContext context,
) async {
  final json = data.json;
  final texts = json is Map ? json['texts'] : null;
  final books = json is Map ? json['books'] : null;
  if (texts is! List || books is! List) {
    throw const FormatException('The companionTexts section has no lists');
  }
  if (texts.length > CompanionTextLimits.maxBackupTexts ||
      books.length > CompanionTextLimits.maxBackupBooks) {
    throw const FormatException('The companionTexts section is too large');
  }
  final db = context.database;
  var invalid = 0;
  var skipped = 0;

  // The books this import wrote, by id, with the hash they now hold.
  final local = <String, String?>{
    for (final i in await db.select(db.items).get())
      if (context.restoredBookIds.contains(i.id)) i.id: i.contentHash,
  };
  bool resolves(({String id, String? hash}) r) =>
      local.containsKey(r.id) &&
      (r.hash == null || local[r.id] == null || local[r.id] == r.hash);

  // Markers of books that are gone (replace removed their books) or that
  // this import wrote (they start clean) never survive.
  await db.customStatement(
    "DELETE FROM settings WHERE key LIKE '$preservedMarkerPrefix%' AND "
    'substr(key, ${preservedMarkerPrefix.length + 1}) '
    'NOT IN (SELECT id FROM items)',
  );
  for (final book in local.keys) {
    await db.clearPreservedMarker(book);
  }

  // Books that end up owning rows: linked to a text or marked as preserved.
  final owned = <String>{};
  final seenTexts = <String>{};
  for (final raw in texts) {
    final t = _parseText(raw);
    if (t == null) {
      invalid++;
      continue;
    }
    final id = t.row.id.value;
    if (!seenTexts.add(id)) {
      invalid++;
      continue;
    }
    final existing = await (db.select(
      db.companionTexts,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    final wanted = t.book != null && resolves(t.book!) ? t.book!.id : null;
    var linkedTo = existing?.bookId;
    if (existing == null) {
      if (wanted != null &&
          await (db.select(
                db.companionTexts,
              )..where((c) => c.bookId.equals(wanted))).getSingleOrNull() !=
              null) {
        skipped++;
        continue;
      }
      await db
          .into(db.companionTexts)
          .insert(t.row.copyWith(bookId: Value(wanted)));
      linkedTo = wanted;
    } else if (existing.bookId == null && wanted != null) {
      final taken =
          await (db.select(
            db.companionTexts,
          )..where((c) => c.bookId.equals(wanted))).getSingleOrNull() !=
          null;
      if (!taken) {
        await (db.update(db.companionTexts)..where((c) => c.id.equals(id)))
            .write(CompanionTextsCompanion(bookId: Value(wanted)));
        linkedTo = wanted;
      }
    }
    if (wanted != null && linkedTo == wanted) owned.add(wanted);
    if (t.entry['book'] != null && wanted == null) skipped++;
    for (final p in t.preservedFor) {
      if (!resolves(p)) {
        skipped++;
        continue;
      }
      // Only a book without a linked text can hold preserved rows.
      final hasText =
          await (db.select(
            db.companionTexts,
          )..where((c) => c.bookId.equals(p.id))).getSingleOrNull() !=
          null;
      if (hasText || await db.preservedTextOf(p.id) != null) {
        skipped++;
        continue;
      }
      await db.markPreserved(p.id, id);
      owned.add(p.id);
    }
  }

  final seenBooks = <String>{};
  for (final raw in books) {
    if (raw is! Map) {
      invalid++;
      continue;
    }
    final ref = _ref({'id': raw['id'], 'hash': raw['hash']});
    final matches = raw['matches'];
    final corrections = raw['corrections'];
    final position = raw['position'];
    if (ref == null ||
        matches is! List ||
        corrections is! List ||
        (position != null && position is! Map) ||
        matches.length > CompanionTextLimits.maxBackupRowsPerBook ||
        corrections.length > CompanionTextLimits.maxBackupRowsPerBook ||
        !seenBooks.add(ref.id)) {
      invalid++;
      continue;
    }
    if (!resolves(ref) || !owned.contains(ref.id)) {
      skipped++;
      continue;
    }
    for (final m in matches) {
      final audio = m is Map
          ? _int(m['audioChapterIndex'], max: 1 << 30)
          : null;
      final textIndex = m is Map && m['textChapterIndex'] != null
          ? _int(m['textChapterIndex'], max: 1 << 30)
          : null;
      final conf = m is Map ? m['confidence'] : null;
      if (audio == null ||
          (m as Map)['textChapterIndex'] != null && textIndex == null ||
          conf is! num ||
          conf < 0 ||
          conf > 1) {
        invalid++;
        continue;
      }
      await db
          .into(db.textChapterMatches)
          .insert(
            TextChapterMatchesCompanion.insert(
              bookId: ref.id,
              audioChapterIndex: audio,
              textChapterIndex: Value(textIndex),
              origin: 'manual',
              confidence: conf.toDouble(),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    // Hostile values never go in: every point is range-checked, a chapter
    // id must be a canonical audio chapter index, a chapter that already has
    // points here keeps them, and the rest of a chapter goes through the
    // same replacement rule as a live tap (oldest first, so the newest wins,
    // capped per chapter), which leaves them strictly monotonic.
    final byChapter = <String, List<TextCorrectionPoint>>{};
    for (final c in corrections) {
      final chapter = c is Map ? _str(c['audioChapterId']) : null;
      final ms = c is Map ? _int(c['audioMs'], max: 1 << 40) : null;
      final block = c is Map ? _int(c['textBlock'], max: 1 << 30) : null;
      final word = c is Map ? _int(c['wordOffset'], max: 1 << 40) : null;
      final at = c is Map ? _int(c['createdAtMs']) : null;
      if (chapter == null ||
          audioChapterIndexOf(chapter) == null ||
          audioChapterIndexOf(chapter)! >=
              CompanionTextLimits.maxStoredMatchChapters ||
          ms == null ||
          block == null ||
          word == null ||
          word < 1 ||
          at == null) {
        invalid++;
        continue;
      }
      (byChapter[chapter] ??= []).add(
        TextCorrectionPoint(
          bookId: ref.id,
          audioChapterId: chapter,
          audioMs: ms,
          textBlock: block,
          wordOffset: word,
          createdAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
        ),
      );
    }
    for (final entry in byChapter.entries) {
      final have =
          await (db.select(db.textCorrectionPoints)..where(
                (t) =>
                    t.bookId.equals(ref.id) &
                    t.audioChapterId.equals(entry.key),
              ))
              .get();
      if (have.isNotEmpty) continue;
      var kept = <TextCorrectionPoint>[];
      final ordered = [...entry.value]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      for (final p in ordered) {
        kept = insertCorrection(kept, p);
      }
      invalid += entry.value.length - kept.length;
      for (final p in kept) {
        await db
            .into(db.textCorrectionPoints)
            .insert(
              TextCorrectionPointsCompanion.insert(
                bookId: ref.id,
                audioChapterId: p.audioChapterId,
                audioMs: p.audioMs,
                textBlock: p.textBlock,
                wordOffset: p.wordOffset,
                createdAt: p.createdAt,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    }
    if (position is Map) {
      final chapter = _int(position['textChapter'], max: 1 << 30);
      final block = _int(position['blockIndex'], max: 1 << 30);
      final offset = _int(position['charOffset'], max: 1 << 30);
      final at = _int(position['updatedAtMs']);
      if (chapter == null || block == null || offset == null || at == null) {
        invalid++;
      } else {
        await db
            .into(db.textReadingPositions)
            .insert(
              TextReadingPositionsCompanion.insert(
                bookId: ref.id,
                textChapter: chapter,
                blockIndex: block,
                charOffset: Value(offset),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    }
  }
  if (skipped > 0) {
    context.note(
      '$skipped companion text entr${skipped == 1 ? 'y was' : 'ies were'} '
      'left out: the audiobook was not restored by this import.',
    );
  }
  if (invalid > 0) {
    context.note(
      '$invalid unreadable companion text '
      'entr${invalid == 1 ? 'y was' : 'ies were'} left out.',
    );
  }
}

/// The companion text feature for the library registry: it owns no tables
/// (the companion tables are core, schema v5) and no steps; it carries the
/// `companionTexts` backup section.
///
/// ```dart
/// registry.register(companionLibraryFeature(database: () => db));
/// ```
LibraryFeature companionLibraryFeature({
  required LibraryDatabase Function() database,
}) => LibraryFeature(
  id: 'companion',
  steps: const [],
  backupSections: [companionTextsBackupSection(database)],
);
