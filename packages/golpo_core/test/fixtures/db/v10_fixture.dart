/// A fixture database of schema version 10 with rows in every table, used to
/// test `m0011_listening_history`. `library_v10.sqlite` was written by the
/// build that shipped version 10 (`generate_v10.dart` in this directory: the
/// v9 fixture brought to version 10 by the shipped steps, then these rows) and
/// is checked in.
library;

import '../../bdd/runner.dart' show findRepoRoot;
import 'v1_fixture.dart';

/// Absolute path of the checked-in fixture.
String get v10FixturePath =>
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/db/'
    'library_v10.sqlite';

/// What is added to the v9 fixture: details of two sources, one cleared.
const v10Data = [
  "INSERT INTO book_details (book_id, field, value, origin, plugin_id) VALUES ('$v1BookA', 'publisher', 'House', 'plugin', 'org.example.meta')",
  "INSERT INTO book_details (book_id, field, value, origin, plugin_id) VALUES ('$v1BookA', 'isbn', NULL, 'user', NULL)",
];
