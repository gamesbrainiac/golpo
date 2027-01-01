/// The core library schema's migration steps.
library;

import '../library_database.dart';
import 'library_migration.dart';
import 'm0002_linked_files.dart';
import 'm0003_author_search.dart';
import 'm0004_acquisition_attempts.dart';
import 'm0005_companion_texts.dart';
import 'm0006_recent_searches.dart';
import 'm0007_downloads.dart';
import 'm0008_play_queue.dart';
import 'm0009_heard_points.dart';
import 'm0010_book_details.dart';
import 'm0011_listening_history.dart';
import 'm0012_names.dart';
import 'm0013_audio_text_maps.dart';

/// Core steps, oldest first. Schema v1 is the first shipped schema, so the
/// first step brings v1 to v2. A schema change bumps
/// [LibraryDatabase.currentSchemaVersion] and adds one file per step here
/// (`m0002_<what>.dart` defining a [LibraryMigrationStep] with
/// `toVersion: 2`), tested from a fixture database of the previous version.
const List<LibraryMigrationStep> coreLibraryMigrationSteps = [
  m0002LinkedFiles,
  m0003AuthorSearch,
  m0004AcquisitionAttempts,
  m0005CompanionTexts,
  m0006RecentSearches,
  m0007Downloads,
  m0008PlayQueue,
  m0009HeardPoints,
  m0010BookDetails,
  m0011ListeningHistory,
  m0012Names,
  m0013AudioTextMaps,
];

/// A registry holding the core steps and targeting the current schema;
/// features add their own steps to it before the database is opened.
LibraryMigrations coreLibraryMigrations() => LibraryMigrations(
  targetVersion: LibraryDatabase.currentSchemaVersion,
  steps: coreLibraryMigrationSteps,
);
