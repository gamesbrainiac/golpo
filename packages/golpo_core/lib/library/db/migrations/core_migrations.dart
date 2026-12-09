/// The core library schema's migration steps.
library;

import '../library_database.dart';
import 'library_migration.dart';

/// Core steps, oldest first. Schema v1 is the first shipped schema, so
/// there are none yet. A schema change bumps
/// [LibraryDatabase.currentSchemaVersion] and adds one file per step here
/// (`m0002_<what>.dart` defining a [LibraryMigrationStep] with
/// `toVersion: 2`), tested from a fixture database of the previous version.
const List<LibraryMigrationStep> coreLibraryMigrationSteps = [];

/// A registry holding the core steps and targeting the current schema;
/// features add their own steps to it before the database is opened.
LibraryMigrations coreLibraryMigrations() => LibraryMigrations(
  targetVersion: LibraryDatabase.currentSchemaVersion,
  steps: coreLibraryMigrationSteps,
);
