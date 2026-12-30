@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Directory _pluginsDir() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = Directory('${dir.path}/plugins');
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('plugins/ not found');
    dir = parent;
  }
}

void main() {
  // A 1.0 plugin must keep installing and running after the host moved to
  // API 1.1 (add-librivox-debrid 1.3).
  group('first-party plugin manifests on the 1.1 host', () {
    final manifests = [
      for (final d in _pluginsDir().listSync().whereType<Directory>())
        if (d.uri.pathSegments.reversed.skip(1).first.startsWith('org.golpo.'))
          File('${d.path}/manifest.json'),
    ];

    // The plugins of the repository, not those of the app: only the open
    // edition has Audnexus (complete-book-details D8), and no bundle has the
    // mock store.
    test('plugins/ holds exactly the five first-party plugins', () {
      expect(
        [
          for (final file in manifests)
            file.parent.uri.pathSegments.reversed.skip(1).first,
        ],
        unorderedEquals([
          'org.golpo.audnexus',
          'org.golpo.gutenberg',
          'org.golpo.librivox',
          'org.golpo.mockstore',
          'org.golpo.openlibrary',
        ]),
      );
    });

    // Secret-setting keychain names must not overlap (PLG-122): no
    // first-party plugin id may end in `.setting`.
    test('no first-party plugin id ends in .setting', () {
      for (final file in manifests) {
        final json =
            jsonDecode(file.readAsStringSync())! as Map<String, Object?>;
        expect(json['id'], isNot(endsWith('.setting')));
      }
    });

    for (final file in manifests) {
      test('${file.parent.uri.pathSegments.reversed.skip(1).first} validates '
          'and is compatible', () {
        final json =
            jsonDecode(file.readAsStringSync())! as Map<String, Object?>;
        final result = validateManifest(json);
        expect(result.errors, isEmpty, reason: result.errors.join('; '));
        expect(
          checkApiCompatibility(result.manifest!.apiVersion),
          isA<ApiCompatible>(),
        );
        // LibriVox moved to API 1.1 with its debrid settings (add-librivox-debrid
        // 4.3), to 1.2 with the preparing detail (7.3) and to 1.3 with
        // any-website access for the providers' links (NET-102). It and the mock
        // store send item tags, which need 1.4.
        final sendsTags =
            file.path.contains('org.golpo.librivox') ||
            file.path.contains('org.golpo.mockstore');
        expect(
          result.manifest!.apiVersion,
          sendsTags ? const ApiVersion(1, 4) : const ApiVersion(1, 0),
        );
      });
    }
  });
}
