/// The `plugin_book_metadata` table (feature `plugin`, version
/// [pluginBookMetadataVersion]): what an import-time lookup found for a book
/// (add-plugin-runtime design W10; task 8.7).
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';

/// The feature version whose step creates `plugin_book_metadata`.
const int pluginBookMetadataVersion = 13;

/// `CREATE TABLE plugin_book_metadata`: at most one row per book and plugin.
/// `candidates` is JSON (every field of each kept candidate); `updated_us` is
/// microseconds since the epoch (UTC). Rows go with their book (cascade) and
/// with the plugin that produced them ([LibraryBookMetadataStore
/// .deleteForPlugin]); they are not part of the library backup.
const String createPluginBookMetadataTableSql =
    'CREATE TABLE plugin_book_metadata ('
    'book_id TEXT NOT NULL REFERENCES items (id) ON DELETE CASCADE, '
    'plugin_id TEXT NOT NULL, '
    'state TEXT NOT NULL, '
    'candidates TEXT NOT NULL, '
    'updated_us INTEGER NOT NULL, '
    'PRIMARY KEY (book_id, plugin_id)'
    ') WITHOUT ROWID';

/// How one plugin's lookup for one book ended.
enum EnrichmentState {
  /// A candidate at or above the threshold was applied.
  applied,

  /// Candidates were kept below the threshold; the user may choose.
  needsChoice,

  /// The plugin answered with no candidates.
  noMatch,

  /// The lookup failed (offline, rate-limited, plugin error, timeout) and is
  /// not retried automatically.
  unavailable,
}

/// One stored lookup.
final class BookMetadataRecord {
  const BookMetadataRecord({
    required this.bookId,
    required this.pluginId,
    required this.state,
    required this.candidates,
    required this.updatedAt,
  });

  final String bookId;
  final String pluginId;
  final EnrichmentState state;
  final List<PluginMetadataCandidate> candidates;
  final DateTime updatedAt;
}

/// Where the enrichment service keeps its findings.
abstract interface class BookMetadataStore {
  Future<void> save(
    String bookId,
    String pluginId,
    EnrichmentState state,
    List<PluginMetadataCandidate> candidates,
  );

  Future<BookMetadataRecord?> load(String bookId, String pluginId);
}

/// The [BookMetadataStore] in the library database.
final class LibraryBookMetadataStore implements BookMetadataStore {
  LibraryBookMetadataStore(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final LibraryDatabase _db;
  final DateTime Function() _now;

  @override
  Future<void> save(
    String bookId,
    String pluginId,
    EnrichmentState state,
    List<PluginMetadataCandidate> candidates,
  ) => _db.customInsert(
    'INSERT OR REPLACE INTO plugin_book_metadata (book_id, plugin_id, '
    'state, candidates, updated_us) VALUES (?, ?, ?, ?, ?)',
    variables: [
      Variable<String>(bookId),
      Variable<String>(pluginId),
      Variable<String>(state.name),
      Variable<String>(jsonEncode([for (final c in candidates) _encode(c)])),
      Variable<int>(_now().toUtc().microsecondsSinceEpoch),
    ],
  );

  @override
  Future<BookMetadataRecord?> load(String bookId, String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT state, candidates, updated_us FROM plugin_book_metadata '
          'WHERE book_id = ? AND plugin_id = ?',
          variables: [Variable<String>(bookId), Variable<String>(pluginId)],
        )
        .get();
    if (rows.isEmpty) return null;
    final r = rows.single;
    final state = EnrichmentState.values.where(
      (s) => s.name == r.read<String>('state'),
    );
    if (state.isEmpty) return null;
    final raw = jsonDecode(r.read<String>('candidates')) as List<Object?>;
    return BookMetadataRecord(
      bookId: bookId,
      pluginId: pluginId,
      state: state.single,
      candidates: [for (final c in raw) _decode(c! as Map<String, Object?>)],
      updatedAt: DateTime.fromMicrosecondsSinceEpoch(
        r.read<int>('updated_us'),
        isUtc: true,
      ),
    );
  }

  /// Removes everything [pluginId] produced (its removal wipe).
  Future<void> deleteForPlugin(String pluginId) => _db.customStatement(
    'DELETE FROM plugin_book_metadata WHERE plugin_id = ?',
    [pluginId],
  );
}

Map<String, Object?> _encode(PluginMetadataCandidate c) {
  final d = c.details;
  final i = d.item;
  final date = d.releaseDate;
  return {
    'confidence': c.confidence,
    'id': i.id,
    'title': i.title,
    'authors': i.authors,
    'narrators': i.narrators,
    'durationSeconds': i.durationSeconds,
    'coverUrl': i.coverUrl?.toString(),
    'availability': switch (i.availability) {
      OwnedAvailability() => 'owned',
      FreeAvailability() => 'free',
      CreditAvailability(:final credits) => credits,
    },
    'description': d.description,
    'publisher': d.publisher,
    'releaseDate': date == null ? null : [date.year, date.month, date.day],
    'language': d.language,
    'series': d.series == null
        ? null
        : {'name': d.series!.name, 'position': d.series!.position},
    'chapters': [
      for (final ch in d.chapters)
        {'title': ch.title, 'durationSeconds': ch.durationSeconds},
    ],
    'sampleUrl': d.sampleUrl?.toString(),
    'sizeBytes': d.sizeBytes,
    'acquireMethods': [for (final m in d.acquireMethods) m.wireName],
  };
}

PluginMetadataCandidate _decode(Map<String, Object?> m) {
  final availability = m['availability'];
  final date = m['releaseDate'] as List<Object?>?;
  final series = m['series'] as Map<String, Object?>?;
  return PluginMetadataCandidate(
    confidence: (m['confidence']! as num).toDouble(),
    details: PluginBookDetails(
      item: PluginBookItem(
        id: m['id']! as String,
        title: m['title']! as String,
        authors: [...(m['authors']! as List<Object?>).cast<String>()],
        narrators: [...(m['narrators']! as List<Object?>).cast<String>()],
        durationSeconds: m['durationSeconds'] as int?,
        coverUrl: _uri(m['coverUrl']),
        availability: switch (availability) {
          'owned' => const OwnedAvailability(),
          final int credits => CreditAvailability(credits),
          _ => const FreeAvailability(),
        },
      ),
      description: m['description'] as String?,
      publisher: m['publisher'] as String?,
      releaseDate: date == null
          ? null
          : PluginReleaseDate(
              date[0]! as int,
              date[1] as int?,
              date[2] as int?,
            ),
      language: m['language'] as String?,
      series: series == null
          ? null
          : PluginSeries(
              name: series['name']! as String,
              position: (series['position'] as num?)?.toDouble(),
            ),
      chapters: [
        for (final c
            in (m['chapters']! as List<Object?>).cast<Map<String, Object?>>())
          PluginChapter(
            title: c['title']! as String,
            durationSeconds: c['durationSeconds'] as int?,
          ),
      ],
      sampleUrl: _uri(m['sampleUrl']),
      sizeBytes: m['sizeBytes'] as int?,
      acquireMethods: [
        for (final w in (m['acquireMethods']! as List<Object?>))
          AcquireMethod.values.firstWhere((a) => a.wireName == w),
      ],
    ),
  );
}

Uri? _uri(Object? v) => v == null ? null : Uri.parse(v as String);
