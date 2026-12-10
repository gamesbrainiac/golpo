// Writes the machine-readable limits table (task 2.17, REF-105).
//
// usage (from packages/golpo_plugin_host):
//   fvm dart run tool/export_limits.dart          rewrite both copies below
//   fvm dart run tool/export_limits.dart --stdout print the JSON instead
//   fvm dart run tool/export_limits.dart --check  exit 1 when a copy is stale
//
// Copies, byte for byte the same file:
//   packages/golpo_plugin_host/policy/limits.json
//   packages/plugin_sdk/policy/limits.json   (shipped in the npm package)
//
// This is the only generator; the SDK never parses policy.dart. The paths are
// resolved from this script, so the working directory does not matter.
import 'dart:io';

import 'package:golpo_plugin_host/src/policy_table.dart';

void main(List<String> args) {
  final json = policyLimitsJson();
  if (args.contains('--stdout')) {
    stdout.write(json);
    return;
  }
  final root = File.fromUri(Platform.script).parent.parent; // the package
  final copies = [
    File('${root.path}/policy/limits.json'),
    File('${root.path}/../plugin_sdk/policy/limits.json'),
  ];
  if (args.contains('--check')) {
    final stale = [
      for (final file in copies)
        if (!file.existsSync() || file.readAsStringSync() != json) file.path,
    ];
    if (stale.isNotEmpty) {
      stderr.writeln(
        'stale limits copies: ${stale.join(', ')}\n'
        'regenerate with: cd packages/golpo_plugin_host && '
        'fvm dart run tool/export_limits.dart',
      );
      exit(1);
    }
    return;
  }
  for (final file in copies) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(json);
  }
}
