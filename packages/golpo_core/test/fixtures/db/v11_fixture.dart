/// A fixture database of schema version 11 with rows in every table, used to
/// test `m0012_names`. `library_v11.sqlite` was written by the build that
/// shipped version 11 (`generate_v11.dart` in this directory: the v10 fixture
/// brought to version 11 by the shipped steps, then these rows) and is checked
/// in.
library;

import '../../bdd/runner.dart' show findRepoRoot;
import 'v1_fixture.dart';

/// Absolute path of the checked-in fixture.
String get v11FixturePath =>
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/db/'
    'library_v11.sqlite';

/// What is added to the v10 fixture: audio that was played, an answer about
/// earlier listening and two summaries.
const v11Data = [
  "INSERT INTO played_stretches (book_id, start_ms, end_ms) VALUES ('$v1BookA', 0, 600000)",
  "INSERT INTO heard_before_answers (book_id, heard) VALUES ('$v1BookA', 1)",
  "INSERT INTO book_summaries (book_id, kind, subject, name, audio_chapter, text_chapter, block_end, model, fingerprint, body, created_at) VALUES ('$v1BookA', 'chapter', '0', NULL, 0, 0, 12, 'gemma', 'f0', 'A chapter.', $v1AddedAt)",
  "INSERT INTO book_summaries (book_id, kind, subject, name, audio_chapter, text_chapter, block_end, model, fingerprint, body, created_at) VALUES ('$v1BookA', 'character', 'mina', 'Mina', 0, 0, 12, 'gemma', 'f1', 'A person.', $v1AddedAt)",
];
