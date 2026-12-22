/// Loader for the golden chapter-list fixtures of the `chapter-matching`
/// features: `test/fixtures/chapter_matching/*.json` (format in its README).
library;

import 'dart:convert';
import 'dart:io';

import '../bdd/runner.dart' show findRepoRoot;

/// The folder holding the golden chapter-list fixtures.
Directory chapterMatchingFixtureDir() => Directory(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/chapter_matching',
);

/// The names of the fixtures (file names without `.json`), sorted.
List<String> chapterMatchingFixtureNames() => [
  for (final f in chapterMatchingFixtureDir().listSync())
    if (f is File && f.path.endsWith('.json'))
      f.uri.pathSegments.last.replaceAll('.json', ''),
]..sort();

/// The decoded JSON of the fixture [name].
Map<String, Object?> loadChapterMatchingFixture(String name) {
  final file = File('${chapterMatchingFixtureDir().path}/$name.json');
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}
