// Writes the machine-readable limits table, `policy/limits.json` (task 2.17).
//
// usage (from packages/golpo_plugin_host):
//   fvm dart run tool/export_limits.dart          rewrite policy/limits.json
//   fvm dart run tool/export_limits.dart --stdout print it instead
//
// The plugin SDK reads the committed file; test/policy_test.dart fails when
// it is stale.
import 'dart:io';

import 'package:golpo_plugin_host/src/policy_table.dart';

void main(List<String> args) {
  final json = policyLimitsJson();
  if (args.contains('--stdout')) {
    stdout.write(json);
    return;
  }
  File('policy/limits.json').writeAsStringSync(json);
}
