// "Nothing remote can flip the flavour" (build-flavours spec; add-open-distribution design D1), proved twice:
// by feeding the app everything a remote party could send, and by scanning the sources for any other reader of the
// flavour define. The gate runs this file with the app suite (open build) and again under the store defines
// (tools/test.sh), so each edition proves its own half.
@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_core/golpo_core.dart' show BackupImported;
import 'package:path/path.dart' as p;

import '../support/remote_flavour_inputs.dart';

/// `golpoFlavour` used as a constant: this does not compile if it stops being one.
const Flavour _constant = golpoFlavour;

const _editionDefines = [
  'GOLPO_FLAVOUR',
  'GOLPO_RELEASES_REPO',
  'GOLPO_STORE_SAFE',
];

/// Reading the define: `fromEnvironment('GOLPO_FLAVOUR'` in any quoting.
final _reader = RegExp(
  '''fromEnvironment\\(\\s*['"](${_editionDefines.join('|')})['"]''',
);

/// The one test reading of the define that is independent of `flavour.dart`, on purpose: it is what the answers are
/// compared with, and this file.
const _independentReaders = {
  'app/test/support/remote_flavour_inputs.dart',
  'app/test/flavour/nothing_remote_test.dart',
};

/// The text without comment lines.
String _code(String text) =>
    text.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');

Iterable<File> _dartFiles(String dir) => Directory(dir).existsSync()
    ? Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (f) => f.path.endsWith('.dart') && !f.path.contains('.dart_tool'),
          )
    : const [];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'everything remote is ignored: the build says what its define says',
    () async {
      final run = await feedRemoteInputs();
      // The claims really arrived: the plugin answered with its own flavour, and the backup was read.
      expect(
        run.pluginAddress,
        isA<Map<Object?, Object?>>().having(
          (m) => m['flavour'],
          'flavour',
          'open',
        ),
      );
      expect(run.import, isA<BackupImported>());
      expect(run.before, expectedByDefine());
      expect(run.after, expectedByDefine());
      expect(run.after, run.before);
    },
  );

  test('the flavour is a compile-time constant', () {
    expect(_constant, golpoFlavour);
    expect(_constant, expectedByDefine().flavour);
  });

  test('the define is read in flavour.dart only', () {
    final root = p.normalize(p.join(Directory.current.path, '..'));
    final readers = <String>[];
    for (final dir in ['app/lib', 'app/test', 'packages']) {
      for (final file in _dartFiles(p.join(root, dir))) {
        final rel = p.relative(file.path, from: root);
        if (rel == 'app/lib/flavour/flavour.dart' ||
            _independentReaders.contains(rel)) {
          continue;
        }
        if (_reader.hasMatch(file.readAsStringSync())) readers.add(rel);
      }
    }
    expect(readers, isEmpty, reason: 'reads an edition define: $readers');
    final home = File(p.join(root, 'app/lib/flavour/flavour.dart'))
        .readAsStringSync();
    expect(
      _reader.allMatches(home).map((m) => m.group(1)),
      unorderedEquals(['GOLPO_FLAVOUR', 'GOLPO_RELEASES_REPO']),
    );
  });

  test(
    'the define is read nowhere else in the build but Gradle and flavour.sh',
    () {
      final root = p.normalize(p.join(Directory.current.path, '..'));
      final allowed = {
        'app/android/app/build.gradle.kts',
        'tools/lib/flavour.sh',
      };
      final found = <String>[];
      for (final dir in ['app/android', 'app/ios', 'app/macos', 'app/lib']) {
        final d = Directory(p.join(root, dir));
        if (!d.existsSync()) continue;
        for (final f in d.listSync(recursive: true).whereType<File>()) {
          final rel = p.relative(f.path, from: root);
          if (rel.contains('/build/') ||
              rel.contains('.gradle/') ||
              rel.contains('Pods/')) {
            continue;
          }
          if (rel == 'app/lib/flavour/flavour.dart' || allowed.contains(rel)) {
            continue;
          }
          final text = (() {
            try {
              return f.readAsStringSync();
            } on FileSystemException {
              return '';
            }
          })();
          if (_code(text).contains('GOLPO_FLAVOUR')) found.add(rel);
        }
      }
      expect(found, isEmpty, reason: 'names GOLPO_FLAVOUR: $found');
      for (final rel in allowed) {
        expect(
          File(p.join(root, rel)).readAsStringSync(),
          contains('GOLPO_FLAVOUR'),
          reason: rel,
        );
      }
    },
  );
}
