/// Runs a device journey on the host exactly as the test copy of the app does
/// on a tablet: the same runner, binding (real time), fixture file and working
/// folder, so a journey that forgets a fixture fails here first. One journey
/// per test file: a process has one test binding.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/e2e/runner.dart';

/// Runs [name] and answers its result file.
Future<Map<String, Object?>> journeyOnHost(String name) async {
  final out = Directory.systemTemp.createTempSync('golpo-e2e-').absolute;
  final home = Directory.current;
  addTearDown(() {
    Directory.current = home;
    out.deleteSync(recursive: true);
  });
  final fixtures = '${out.path}/fixtures.json';
  final made = await Process.run('node', [
    '../tools/e2e-android/fixtures.mjs',
    fixtures,
  ]);
  expect(made.exitCode, 0, reason: '${made.stderr}');
  await runJourney(
    name,
    out,
    loadFixtures: () => File(fixtures).readAsString(),
  );
  // The result file follows the verdict, after the pictures.
  final result = File('${out.path}/$name.json');
  while (!result.existsSync()) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return {
    ...jsonDecode(result.readAsStringSync()) as Map<String, Object?>,
    'log': File('${out.path}/$name.log').readAsStringSync(),
    'files': [for (final f in out.listSync()) f.path.split('/').last],
  };
}
