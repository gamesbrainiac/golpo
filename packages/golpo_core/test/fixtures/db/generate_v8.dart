// Regenerates `library_v8.sqlite`. Run from `packages/golpo_core`:
//
//     fvm dart run test/fixtures/db/generate_v8.dart
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../library/migration_test_support.dart';
import 'v1_fixture.dart';
import 'v8_fixture.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('golpo_v8_');
  try {
    final path = '${dir.path}/$dbName';
    File(v1FixturePath).copySync(path);
    final outcome = await testRunner(
      migrations: LibraryMigrations(
        targetVersion: 8,
        steps: [
          for (final s in coreLibraryMigrationSteps)
            if (s.toVersion <= 8) s,
        ],
      ),
    ).prepare(path);
    if (outcome is! LibraryOpened) throw StateError('$outcome');
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA journal_mode = DELETE');
      v8Data.forEach(db.execute);
    } finally {
      db.close();
    }
    File(path).copySync(v8FixturePath);
  } finally {
    dir.deleteSync(recursive: true);
  }
  stdout.writeln('Wrote $v8FixturePath');
}
