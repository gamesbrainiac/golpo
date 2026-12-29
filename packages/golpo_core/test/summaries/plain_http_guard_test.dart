/// The exception for plain HTTP belongs to the AI client alone
/// (add-book-summaries D2): plugins, downloads and updates keep HTTPS only.
///
/// The rule and the client may be named only in the files listed here. A new
/// user is a failure until it is added to the list, which a reviewer sees.
/// Only the settings and the summaries of the user's AI server belong there.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;

const _summaries = 'packages/golpo_core/lib/src/summaries';

final _rules = <RegExp, Set<String>>{
  // The rule itself, by name or by import.
  RegExp(r'\bisHomeNetworkAddress\b|\bhome_network\.dart\b'): {
    '$_summaries/home_network.dart',
    '$_summaries/ai_server_address.dart',
    '$_summaries/ai_server_client.dart',
  },
  // The client that is allowed to use it.
  RegExp(
    r'\bAiServerClient\b|\bai_server_client\.dart\b|\bsummaries_io\.dart\b',
  ): {
    '$_summaries/ai_server_client.dart',
    'packages/golpo_core/lib/summaries_io.dart',
  },
};

List<String> _violations(Map<String, String> sources) => [
  for (final MapEntry(key: path, value: source) in sources.entries)
    for (final MapEntry(key: name, value: allowed) in _rules.entries)
      if (!allowed.contains(path) &&
          name.hasMatch(
            source.replaceAll(RegExp(r'^\s*//.*', multiLine: true), ''),
          ))
        '$path uses the plain-HTTP exception (${name.pattern})',
];

/// Every Dart file of the repository outside `test` folders.
Map<String, String> _sources() {
  const skipped = {'test', 'build', 'node_modules', 'ephemeral', 'Pods'};
  final root = findRepoRoot();
  final sources = <String, String>{};
  void visit(Directory dir) {
    for (final entry in dir.listSync(followLinks: false)) {
      final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (entry is Directory) {
        if (!skipped.contains(name) && !name.startsWith('.')) visit(entry);
      } else if (entry is File && name.endsWith('.dart')) {
        final path = entry.path.substring(root.path.length + 1);
        sources[path.replaceAll(r'\', '/')] = entry.readAsStringSync();
      }
    }
  }

  visit(root);
  return sources;
}

void main() {
  test('no other part of the repository uses the exception', () {
    final sources = _sources();
    // The scan sees the files that matter.
    expect(
      sources.keys,
      containsAll({
        ..._rules.values.expand((files) => files),
        'packages/golpo_core/lib/src/downloads/io/secure_transfer_policy.dart',
        'packages/golpo_plugin_host/lib/src/services/secure_http_client.dart',
        'app/lib/features/updates/releases_transport.dart',
      }),
    );
    expect(_violations(sources), isEmpty);
  });

  test('every way to it is found', () {
    for (final source in [
      "import 'package:golpo_core/summaries_io.dart';",
      "export 'src/summaries/ai_server_client.dart';",
      "import '../../summaries/home_network.dart' as h;",
      'final allowed = isHomeNetworkAddress(raw);',
      'final test = isHomeNetworkAddress;',
      'final make = AiServerClient.new;',
    ]) {
      expect(
        _violations({'packages/golpo_core/lib/src/net/other.dart': source}),
        isNotEmpty,
        reason: source,
      );
    }
    expect(_violations({'a.dart': '/// See [AiServerClient].'}), isEmpty);
  });
}
