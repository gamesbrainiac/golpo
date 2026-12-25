@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;

/// Guards step 5 of "Writing a migration" in `docs/library-persistence.md`:
/// the schema snapshot of the current version is dumped and committed.
///
/// The comparison below is of table names, their column names (and
/// nullability) and index names. A full comparison would need `drift_dev`'s
/// schema tools (the CLI or its verifier code generation), which are not
/// available to a plain test run, so types, defaults and constraints are not
/// compared here (`migration_*_test.dart` compare migrated and fresh files).
void main() {
  final dir = Directory(
    '${findRepoRoot().path}/packages/golpo_core/drift_schemas',
  );
  final probe = LibraryDatabase(NativeDatabase.memory());
  final version = probe.schemaVersion;
  final file = File('${dir.path}/drift_schema_v$version.json');

  tearDownAll(probe.close);

  test('every schema version up to the current one has its snapshot', () {
    final missing = [
      for (var v = 1; v <= version; v++)
        if (!File('${dir.path}/drift_schema_v$v.json').existsSync())
          'drift_schema_v$v.json',
    ];
    expect(
      missing,
      isEmpty,
      reason:
          'schemaVersion is $version. Dump the snapshot: cd packages/golpo_core '
          '&& fvm dart run drift_dev schema dump '
          'lib/library/db/library_database.dart drift_schemas/',
    );
  });

  test('the database schemaVersion is the migrations\' current version', () {
    expect(version, LibraryDatabase.currentSchemaVersion);
  });

  test('the snapshot of the current version matches the code', () {
    final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    final entities = (json['entities']! as List).cast<Map<String, Object?>>();

    final snapTables = <String, List<String>>{};
    final snapIndexes = <String>{};
    for (final e in entities) {
      final data = e['data']! as Map<String, Object?>;
      if (e['type'] == 'table') {
        snapTables[data['name']! as String] = [
          for (final c
              in (data['columns']! as List).cast<Map<String, Object?>>())
            '${c['name']}${c['nullable'] == true ? '?' : ''}',
        ];
      } else if (e['type'] == 'index') {
        snapIndexes.add(data['name']! as String);
      }
    }

    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final codeTables = <String, List<String>>{
      for (final t in db.allTables)
        t.actualTableName: [
          for (final c in t.$columns) '${c.name}${c.$nullable ? '?' : ''}',
        ],
    };
    final codeIndexes = {
      for (final e in db.allSchemaEntities.whereType<Index>()) e.entityName,
    };

    final fix =
        'The code and drift_schemas/drift_schema_v$version.json disagree: dump '
        'the snapshot again, or add a new schema version (never edit a '
        'shipped one).';
    expect(snapTables, codeTables, reason: fix);
    expect(snapIndexes, codeIndexes, reason: fix);
  });
}
