/// A fixture database of schema version 9 with rows in every table, used to
/// test `m0010_book_details`. `library_v9.sqlite` was written by the build
/// that shipped version 9 (`generate_v9.dart` in this directory: the v8
/// fixture brought to version 9 by the shipped steps, then these rows) and is
/// checked in.
library;

import '../../bdd/runner.dart' show findRepoRoot;
import 'v1_fixture.dart';

/// Absolute path of the checked-in fixture.
String get v9FixturePath =>
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/db/'
    'library_v9.sqlite';

/// A book without an author whose cover the user removed.
const v9BookC = '9c9c9c9c-0000-4000-8000-00000000000c';

/// The cover of [v1BookA].
const v9CoverPath = 'Covers/$v1BookA.jpg';

/// What is added to the v8 fixture: a cover, a place found by listening, and a book
/// whose author is missing and whose cover the user removed.
const v9Data = [
  "UPDATE items SET cover_path = '$v9CoverPath' WHERE id = '$v1BookA'",
  "INSERT INTO text_heard_points (book_id, audio_chapter_id, audio_ms, text_block, word_offset, created_at) VALUES ('$v1BookA', '0', 90000, 2, 205, $v1PlayedAt)",
  "INSERT INTO items (id, kind, parent_id, sort_order, title, title_normalized, author, cover_path, content_hash, added_at) VALUES ('$v9BookC', 'book', NULL, 9, 'Untitled Tape', 'untitled tape', NULL, NULL, 'hash-c', $v1AddedAt)",
  "INSERT INTO settings (key, value) VALUES ('book.$v9BookC.edited', 'cover')",
];
