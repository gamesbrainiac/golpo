/// A fixture database of schema version 12 with rows in every table, used to
/// test `m0013_audio_text_maps`. `library_v12.sqlite` was written by the build
/// that shipped version 12 (`generate_v12.dart` in this directory: the v11
/// fixture brought to version 12 by the shipped steps, then these rows) and is
/// checked in.
library;

import '../../bdd/runner.dart' show findRepoRoot;
import 'v1_fixture.dart';

/// Absolute path of the checked-in fixture.
String get v12FixturePath =>
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/db/'
    'library_v12.sqlite';

/// What is added to the v11 fixture: the people and places of a chapter and
/// the list joined from them.
const v12Data = [
  "INSERT INTO chapter_names (book_id, text_chapter, audio_chapter, block_end, model, fingerprint, body, created_at) VALUES ('$v1BookA', 0, 0, 12, 'gemma', 'f2', '[]', $v1AddedAt)",
  "INSERT INTO joined_names (book_id, model, fingerprint, body, created_at) VALUES ('$v1BookA', 'gemma', 'f3', '{}', $v1AddedAt)",
];
