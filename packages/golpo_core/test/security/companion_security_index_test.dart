// The one place that proves the security tests of companion texts are all
// there (add-companion-texts task 5.4; design D15). It reads the real files:
//
// - The specs. A scenario that belongs to a security requirement, or whose
//   words say that something is refused, protected or never fetched
//   (`isSecurityScenario`), needs a feature scenario of the same name tagged
//   `@security` that really runs; and no other scenario carries the tag. The
//   domain runner gives such a scenario the package:test tag `security`, the
//   widget generator does the same for the app.
// - The hostile files. A test that uses a builder of a hostile corpus, or
//   that calls its input hostile, needs the tag, and may not be skipped. The
//   builders are whatever the corpus files declare, so a new one counts at
//   once; only the harmless helpers are named here.
//
// The tests that show what the tag stands for: `hostile_corpus_test.dart` and
// `reader_security_test.dart` in `test/companion/`, the reader itself in
// `app/test/features/player/text/security_test.dart`, and the way from a
// plugin's answer to the download queue in
// `packages/golpo_plugin_host/test/security/text_content_key_path_test.dart`.
@Tags(['security'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:test/test.dart';

import '../support/security_index.dart';

final _root = findRepoRoot();

/// The capabilities of companion texts. `plugin-gutenberg` is not one: it is
/// one well-behaved plugin, tested with the SDK.
const _capabilities = {'companion-texts', 'text-reader', 'chapter-matching'};

/// The capability whose requirements about texts count too.
const _hostApi = 'plugin-host-api';

/// The files that build hostile books.
const _corpora = [
  'packages/golpo_core/test/support/epub_hostile_corpus.dart',
  'packages/golpo_core/test/support/drm_fixtures.dart',
  'app/test/support/hostile_book_harness.dart',
];

/// What the corpus files declare that builds nothing hostile.
const _harmless = {
  // A good EPUB and its parts.
  'minimalEpub',
  'minimalEpubEntries',
  'minimalEpubNames',
  'obfuscationOnlyXml',
  'onePixelPngBytes',
  // Helpers that read or record.
  'entryRatio',
  'centralRecordOffsets',
  'RecordingImportFileSystem',
  'NetworkRecorder',
  'PathRecordingFileSystem',
};

const _testRoots = [
  'packages/golpo_core/test',
  'packages/golpo_plugin_host/test',
  'app/test',
];

String _relative(File f) => f.path.substring(_root.path.length + 1);

String _read(String path) => File('${_root.path}/$path').readAsStringSync();

/// The spec files of [capability], in the main specs and the open changes.
List<File> _specsOf(String capability) => [
  File('${_root.path}/openspec/specs/$capability/spec.md'),
  for (final change in Directory('${_root.path}/openspec/changes').listSync())
    if (change is Directory && !change.path.endsWith('/archive'))
      File('${change.path}/specs/$capability/spec.md'),
].where((f) => f.existsSync()).toList();

/// `<capability>: <scenario>` of every security scenario in the specs.
Set<String> _wanted() => {
  for (final capability in [..._capabilities, _hostApi])
    for (final spec in _specsOf(capability))
      for (final s in specScenarios(spec.readAsStringSync()))
        if ((capability != _hostApi || _aboutTexts(s.requirement)) &&
            isSecurityScenario(s))
          '$capability: ${s.name}',
};

bool _aboutTexts(String requirement) =>
    RegExp(r'\btexts?\b', caseSensitive: false).hasMatch(requirement);

typedef _Built = ({String id, String where, bool tagged, String? idle});

/// The feature scenarios of the same capabilities.
List<_Built> _built() => [
  for (final file in discoverFeatureFiles(_root))
    if (capabilityOf(_relative(file)) case final capability?
        when _capabilities.contains(capability) || capability == _hostApi)
      for (final (feature, scenario) in _scenariosOf(file))
        (
          id: '$capability: ${scenario.name}',
          where: '${_relative(file)}:${scenario.line}',
          tagged: testTagsOf(feature, scenario).contains('security'),
          idle: shouldSkip(scenario.tags, inContainer: false),
        ),
];

List<(GherkinFeature, GherkinScenario)> _scenariosOf(File file) {
  final feature = parseFeature(file.readAsStringSync(), file: _relative(file));
  return [for (final s in feature.scenarios) (feature, s)];
}

/// Test files, without the shared support, the step files (their scenarios
/// are checked against the specs), generated tests, and the fuzz tests,
/// which never run with the others.
List<TestSource> _tests() => [
  for (final root in _testRoots)
    for (final f in dartFilesBelow(Directory('${_root.path}/$root')))
      if (f.path.endsWith('_test.dart') &&
          !RegExp('/test/(bdd|support|steps|fuzz)/').hasMatch(f.path))
        TestSource(_relative(f), f.readAsStringSync()),
];

void main() {
  late final wanted = _wanted();
  late final built = _built();
  late final tests = _tests();

  group('the specs and the tag', () {
    test('every security scenario has a tagged scenario that runs', () {
      // The rule still finds the specs' own words.
      expect(
        wanted,
        containsAll([
          'companion-texts: Zip bomb',
          'companion-texts: DRM-protected MOBI',
          'text-reader: Offline reading makes no requests',
          'plugin-host-api: Descriptor with a content key is rejected',
        ]),
      );
      final problems = [
        for (final id in wanted)
          if (!built.any((b) => b.id == id))
            '$id: no feature scenario'
          else
            for (final b in built)
              if (b.id == id)
                if (!b.tagged)
                  '$id: ${b.where} is not tagged @security'
                else if (b.idle != null)
                  '$id: ${b.where} does not run (${b.idle})',
      ];
      expect(problems, isEmpty);
    });

    test('no other scenario carries the tag', () {
      final extra = [
        for (final b in built)
          if (b.tagged && !wanted.contains(b.id)) '${b.where} ${b.id}',
      ];
      expect(extra, isEmpty);
    });

    test('no other capability carries the tag, but for spending', () {
      // `spending_security_test.dart` holds search-to-listen to its spec.
      final elsewhere = {
        for (final file in discoverFeatureFiles(_root))
          for (final (_, scenario) in _scenariosOf(file))
            if (scenario.tags.contains(securityTag))
              capabilityOf(_relative(file)),
      }.difference({..._capabilities, _hostApi});
      expect(elsewhere, {'search-to-listen'});
    });

    test('every package that uses the tag declares it', () {
      for (final package in [
        'packages/golpo_core',
        'packages/golpo_plugin_host',
        'app',
      ]) {
        final config = _read('$package/dart_test.yaml');
        expect(
          config,
          matches(RegExp(r'^tags:\n(?:.*\n)*?  security:', multiLine: true)),
          reason: package,
        );
        expect(
          RegExp('^exclude_tags:.*security', multiLine: true).hasMatch(config),
          isFalse,
          reason: package,
        );
      }
    });

    test('a new scenario in security words is wanted, another is not', () {
      const spec = '''
### Requirement: Reading aloud
The app SHALL read.

#### Scenario: Plain
- **THEN** the text is read

#### Scenario: Trap
- **THEN** the file is rejected

### Requirement: Font safety
#### Scenario: Any
- **THEN** the text is read
''';
      expect(
        [
          for (final s in specScenarios(spec))
            if (isSecurityScenario(s)) s.name,
        ],
        ['Trap', 'Any'],
      );
    });
  });

  group('the hostile files and the tag', () {
    final corpora = [
      for (final path in _corpora) TestSource(path, _read(path)),
    ];
    final declared = {for (final c in corpora) ...c.declarations};
    final builders = declared.difference(_harmless);

    test('the corpora are where this test looks', () {
      expect(
        builders,
        containsAll([
          'hostileEpubCorpus',
          'epubWithEntryNamed',
          'epubWithEncryptionXml',
          'mobiFile',
          'hostileMobi',
        ]),
      );
      expect(_harmless.difference(declared), isEmpty, reason: 'gone');
      // Another support file named like a corpus of books belongs here.
      final named = [
        for (final root in _testRoots)
          for (final f in dartFilesBelow(
            Directory('${_root.path}/$root/support'),
          ))
            if (RegExp(
              r'(hostile_(book|epub|mobi|text)|(epub|mobi|text)_hostile|drm)',
            ).hasMatch(f.uri.pathSegments.last))
              _relative(f),
      ];
      expect(named.toSet(), _corpora.toSet());
    });

    test('every hostile builder is used by a tagged test or a step', () {
      final steps = [
        for (final root in _testRoots)
          for (final f in dartFilesBelow(
            Directory('${_root.path}/$root/steps'),
          ))
            TestSource(_relative(f), f.readAsStringSync()),
      ];
      final used = {
        for (final b in builders)
          if (tests.any((t) => t.names(b) && t.untagged(words: {b}).isEmpty) ||
              corpora.any((c) => c.uses(b)) ||
              steps.any((s) => s.names(b)))
            b,
      };
      expect(builders.difference(used), isEmpty);
    });

    test('every test that uses one is tagged and runs', () {
      expect([for (final t in tests) ...t.untagged(words: builders)], isEmpty);
    });

    test('every companion text test that calls its input hostile is '
        'tagged and runs', () {
      final companion = [
        for (final t in tests)
          if (RegExp(
            '/test/companion/|/text_[a-z_]*_test|/companion_text/|/player/text/',
          ).hasMatch(t.path))
            t,
      ];
      expect(companion, hasLength(greaterThan(40)));
      expect([for (final t in companion) ...t.untagged(titles: true)], isEmpty);
    });

    test('every test of a text descriptor with a content key is tagged', () {
      final found = [
        for (final t in tests)
          if (t.quotes('contentKey') &&
              (t.quotes('getTextDownload') ||
                  t.names('validateTextDownloadDescriptor')))
            t,
      ];
      expect(
        found.map((t) => t.path),
        contains(
          'packages/golpo_plugin_host/test/security/'
          'text_content_key_path_test.dart',
        ),
      );
      expect([
        for (final t in found)
          if (!t.fileTagged) t.path,
      ], isEmpty);
    });

    // What the checks above would say about a case added without the tag.
    const shapes = <String, (String, int)>{
      'a bare test': ("test('a', () => link(evil()));", 1),
      'a tagged test': ("test('a', () => link(evil()), tags: 'security');", 0),
      'a tagged group': (
        "group('g', () { test('a', () => evil()); }, tags: ['x', 'security']);",
        0,
      ),
      'a neighbour of a tagged test': (
        "test('a', () => 1, tags: 'security'); test('b', () => evil());",
        1,
      ),
      'another tag': ("test('a', () => evil(), tags: 'perf');", 1),
      'the tag inside the body only': (
        "test('a', () { f(tags: 'security'); evil(); });",
        1,
      ),
      'a tagged file': (
        "@Tags(['security'])\nlibrary;\ntest('a', () => evil());",
        0,
      ),
      'a tag in a comment': (
        "// @Tags(['security'])\ntest('a', () => evil());",
        1,
      ),
      'a skipped test': (
        "test('a', () => evil(), tags: 'security', skip: 'later');",
        1,
      ),
      'a helper outside any test': ('final x = evil();', 1),
      'a use inside a string': (r"test('a ${evil()}', () => 1);", 1),
      'a hostile title': ("test('hostile input', () => 1);", 1),
      'only a comment and an import': (
        "import 'x.dart' show evil;\n// evil()\ntest('a', () => 1);",
        0,
      ),
    };
    for (final MapEntry(key: what, value: (source, count)) in shapes.entries) {
      test('$what: ${count == 0 ? 'fine' : 'reported'}', () {
        expect(
          TestSource('x.dart', source).untagged(words: {'evil'}, titles: true),
          hasLength(count),
        );
      });
    }
  });
}
