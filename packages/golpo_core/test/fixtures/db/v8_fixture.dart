/// A fixture database of schema version 8 with rows in every table, used to
/// test `m0009_heard_points`. `library_v8.sqlite` was written by the build
/// that shipped version 8 (`generate_v8.dart` in this directory: the v1
/// fixture brought to version 8 by the shipped steps, then these rows) and is
/// checked in.
library;

import '../../bdd/runner.dart' show findRepoRoot;
import 'v1_fixture.dart';

/// Absolute path of the checked-in fixture.
String get v8FixturePath =>
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/db/'
    'library_v8.sqlite';

/// The linked text of [v1BookA].
const v8TextId = 'text-a';

/// The rows added to the v1 fixture's books, parts, chapters and progress: a
/// linked and an unlinked text, matches, positions and correction points, and
/// one row or more in every other table.
const v8Data = [
  "INSERT INTO settings (key, value) VALUES ('theme', 'dark')",
  "INSERT INTO settings (key, value) VALUES ('companion.preserved.$v1BookB', 'text-b')",
  "INSERT INTO linked_grants (uri, kind, taken_at) VALUES ('content://tree/1', 'tree', $v1AddedAt)",
  "INSERT INTO acquisition_attempts (id, plugin_id, plugin_name, source_id, title, method, credit_cost, outcome, started_at) VALUES ('at1', 'p', 'P', 's', 'T', 'free', 0, 'succeeded', $v1AddedAt)",
  "INSERT INTO companion_texts (id, book_id, format, title, authors, language, source_kind, size, sha256, converted_version, whole_book_estimate, imported_at) VALUES ('$v8TextId', '$v1BookA', 'epub', 'Pather Panchali', 'Bibhutibhushan', 'bn', 'device', 10, 'abc', 1, 1, $v1AddedAt)",
  "INSERT INTO companion_texts (id, book_id, format, title, source_kind, size, sha256, converted_version, imported_at) VALUES ('text-b', NULL, 'txt', 'Débuts', 'device', 11, 'def', 1, $v1AddedAt)",
  "INSERT INTO text_chapter_matches (book_id, audio_chapter_index, text_chapter_index, origin, confidence) VALUES ('$v1BookA', 0, 0, 'auto', 0.75)",
  "INSERT INTO text_chapter_matches (book_id, audio_chapter_index, text_chapter_index, origin, confidence) VALUES ('$v1BookA', 1, 2, 'manual', 1.0)",
  "INSERT INTO text_reading_positions (book_id, text_chapter, block_index, char_offset, updated_at) VALUES ('$v1BookA', 1, 7, 3, $v1PlayedAt)",
  "INSERT INTO text_correction_points (book_id, audio_chapter_id, audio_ms, text_block, word_offset, created_at) VALUES ('$v1BookA', '0', 60000, 1, 101, $v1PlayedAt)",
  "INSERT INTO text_correction_points (book_id, audio_chapter_id, audio_ms, text_block, word_offset, created_at) VALUES ('$v1BookA', '0', 120000, 4, 444, $v1PlayedAt)",
  "INSERT INTO text_correction_points (book_id, audio_chapter_id, audio_ms, text_block, word_offset, created_at) VALUES ('$v1BookB', '0', 5000, 0, 9, $v1PlayedAt)",
  "INSERT INTO recent_searches (fold_key, query, last_used) VALUES ('dracula', 'Dracula', 5)",
  "INSERT INTO downloads (id, kind, book_id, plugin_id, item_id, title, state, queue_order, enqueued_at, updated_at) VALUES ('d1', 'audio', 'new-book', 'p', 'i', 'T', 'queued', 0, $v1AddedAt, $v1AddedAt)",
  "INSERT INTO download_files (entry_id, ordinal, state, size_bytes, mime_type, updated_at) VALUES ('d1', 0, 'queued', 100, 'audio/mpeg', $v1AddedAt)",
  "INSERT INTO play_queue (book_id, position) VALUES ('$v1BookB', 0)",
];
