// Regenerates `library_v12.sqlite`. Run from `packages/golpo_core`:
//
//     fvm dart run test/fixtures/db/generate_v12.dart
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../library/migration_test_support.dart';
import 'v11_fixture.dart';
import 'v12_fixture.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('golpo_v12_');
  try {
    final path = '${dir.path}/$dbName';
    File(v11FixturePath).copySync(path);
    final outcome = await testRunner(
      migrations: LibraryMigrations(
        targetVersion: 12,
        steps: [
          for (final s in coreLibraryMigrationSteps)
            if (s.toVersion <= 12) s,
        ],
      ),
    ).prepare(path);
    if (outcome is! LibraryOpened) throw StateError('$outcome');
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA journal_mode = DELETE');
      v12Data.forEach(db.execute);
    } finally {
      db.close();
    }
    File(path).copySync(v12FixturePath);
  } finally {
    dir.deleteSync(recursive: true);
  }
  stdout.writeln('Wrote $v12FixturePath');
}
