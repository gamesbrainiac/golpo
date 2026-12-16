// Regenerates `library_v1.sqlite`. Run from `packages/golpo_core`:
//
//     fvm dart run test/fixtures/db/generate_v1.dart
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'v1_fixture.dart';

void main() {
  final file = File(v1FixturePath);
  if (file.existsSync()) file.deleteSync();
  final db = sqlite3.open(file.path);
  try {
    db.execute('PRAGMA journal_mode = DELETE');
    db.execute('BEGIN');
    v1Schema.forEach(db.execute);
    v1Data.forEach(db.execute);
    db.execute('PRAGMA user_version = 1');
    db.execute('COMMIT');
  } finally {
    db.close();
  }
  stdout.writeln('Wrote ${file.path} (${file.lengthSync()} bytes)');
}
