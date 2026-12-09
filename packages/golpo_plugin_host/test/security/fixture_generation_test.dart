/// The fixture generator is deterministic and the committed fixtures are what
/// it generates (task PLG-109). If this fails after changing
/// `tools/plugin-fixtures/`, run `make plugin-fixtures` and commit the result.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:plugin_fixtures/generator.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';

void main() {
  test(
    'two runs give identical bytes, equal to the committed fixtures',
    () async {
      final first = await generateFixtures();
      final second = await generateFixtures();
      expect(second.keys.toList(), first.keys.toList());
      for (final path in first.keys) {
        expect(second[path], first[path], reason: '$path differs between runs');
      }

      final root = FixtureSet.read().root;
      final committed = <String, Uint8List>{
        for (final e in root.listSync(recursive: true))
          if (e is File)
            e.path.substring(root.path.length + 1): e.readAsBytesSync(),
      };
      expect(
        committed.keys.toSet(),
        first.keys.toSet(),
        reason: 'committed files differ from generated ones',
      );
      for (final path in first.keys) {
        expect(
          committed[path],
          first[path],
          reason: '$path is stale: run `make plugin-fixtures`',
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
