/// The hostile fixture folder and its `index.json` agree (task PLG-201): every
/// `.js` file is listed, every listed file exists and starts with the comment
/// naming its scenario, and each scenario is one of
/// `features/plugin-sandbox/`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

Directory _firstExisting(List<String> paths) =>
    paths.map(Directory.new).firstWhere((d) => d.existsSync());

void main() {
  final fixtures = _firstExisting([
    'test/fixtures/hostile',
    'packages/golpo_plugin_host/test/fixtures/hostile',
  ]);
  final features = _firstExisting([
    '../../features/plugin-sandbox',
    'features/plugin-sandbox',
  ]);

  final index =
      (jsonDecode(File('${fixtures.path}/index.json').readAsStringSync())
              as Map<String, Object?>)['fixtures']!
          as List<Object?>;
  final entries = [for (final e in index) e! as Map<String, Object?>];

  final scenarios = <String>{
    for (final f in features.listSync().whereType<File>())
      if (f.path.endsWith('.feature'))
        for (final line in f.readAsLinesSync())
          if (line.trim().startsWith('Scenario:'))
            line.trim().substring('Scenario:'.length).trim(),
  };

  test('every hostile .js file is listed in the index, and vice versa', () {
    final onDisk = {
      for (final f in fixtures.listSync().whereType<File>())
        if (f.path.endsWith('.js')) f.uri.pathSegments.last,
    };
    final listed = [for (final e in entries) e['file']! as String];
    expect(listed.toSet().length, listed.length, reason: 'duplicate entries');
    expect(listed.toSet(), onDisk);
  });

  test('every entry names an existing plugin-sandbox scenario', () {
    for (final e in entries) {
      expect(
        scenarios,
        contains(e['scenario']),
        reason: '${e['file']} names an unknown scenario',
      );
      expect(e['expected'], isA<String>());
      expect((e['expected']! as String).isNotEmpty, isTrue);
    }
  });

  test('every file starts with a comment naming its scenario', () {
    for (final e in entries) {
      final text = File('${fixtures.path}/${e['file']}').readAsStringSync();
      expect(text, contains('// Scenario: ${e['scenario']}\n'));
      expect(text, contains('// Expected: ${e['expected']}\n'));
    }
  });

  test('the folder stays under 60 KB', () {
    final bytes = fixtures.listSync().whereType<File>().fold<int>(
      0,
      (sum, f) => sum + f.lengthSync(),
    );
    expect(bytes, lessThan(60 * 1024));
  });
}
