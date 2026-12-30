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
  // The consent to send text is made where the user's answer is stored. The
  // bare names, so that `.givenFor(a)`, a tear-off and a typedef are found.
  RegExp(r'\b(?:givenFor|consentFromStored)\b'): {
    '$_summaries/ai_server_consent.dart',
    '$_summaries/ai_server_settings.dart',
  },
  // The client that is allowed to use it.
  RegExp(
    r'\bAiServerClient\b|\bai_server_client\.dart\b|\bsummaries_io\.dart\b',
  ): {
    '$_summaries/ai_server_client.dart',
    'packages/golpo_core/lib/summaries_io.dart',
    // Makes the client for the settings and the summaries of the app, and
    // hands out only the interface it declares (SUM-202).
    'app/lib/features/settings/ai_server/ai_server_connection.dart',
  },
  // What the app makes of it: only the controller connects, so that nothing
  // gets past the consent, the withdrawal and the change of the server.
  RegExp(r'\b(?:connectToAiServer|aiServerConnectorProvider)\b'): {
    'app/lib/features/settings/ai_server/ai_server_connection.dart',
    'app/lib/features/settings/ai_server/ai_server_controller.dart',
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

/// Whether the folder [path] (from the repository root) is left out: tests and
/// what tools write. Below a `lib` nothing is, whatever it is called.
bool _isSkipped(String path) {
  const skipped = {'test', 'build', 'node_modules', 'ephemeral', 'Pods'};
  return path
      .split('/')
      .takeWhile((name) => name != 'lib')
      .any((name) => skipped.contains(name) || name.startsWith('.'));
}

/// Every Dart file of the repository outside the skipped folders.
Map<String, String> _sources() {
  final root = findRepoRoot();
  final sources = <String, String>{};
  void visit(Directory dir) {
    for (final entry in dir.listSync(followLinks: false)) {
      final path = entry.path
          .substring(root.path.length + 1)
          .replaceAll(r'\', '/');
      if (entry is Directory) {
        if (!_isSkipped(path)) visit(entry);
      } else if (entry is File && path.endsWith('.dart')) {
        sources[path] = entry.readAsStringSync();
      }
    }
  }

  visit(root);
  return sources;
}

/// The public names that [source], formatted Dart, declares at its top level
/// and in its classes, and every library it hands on. It reads the text: the
/// Dart of Flutter has no `dart:mirrors`.
List<String> _publicNames(String source) {
  final declares = RegExp(r'^(?:  )?(?! )(?:.*?\s)??([\w.]+)\s*[(=;{]');
  final names = <String>[];
  var inClass = false;
  for (final line in source.split('\n')) {
    if (line.isEmpty || line == 'library;') continue;
    if (line.trimLeft().startsWith('//')) continue;
    if (RegExp(r'^(?:export|part)\s').hasMatch(line)) names.add(line);
    final member = line.startsWith('  ');
    if (!member) {
      inClass = RegExp(r'^[\w ]*\b(?:class|mixin|extension|enum)\b')
          .hasMatch(line);
    } else if (!inClass) {
      continue; // the body of a function
    }
    final name = declares.firstMatch(line)?[1];
    if (name != null && !name.split('.').any((n) => n.startsWith('_'))) {
      names.add(name);
    }
  }
  return names;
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

  test('nothing below a lib folder is skipped', () {
    for (final path in [
      'packages/golpo_plugin_host/lib/src/build',
      'packages/golpo_plugin_host/lib/test',
      'app/lib/features/node_modules/build',
      'app/lib/.hidden',
      'tools/plugin-fixtures/bin',
    ]) {
      expect(_isSkipped(path), isFalse, reason: path);
    }
    for (final path in [
      'packages/golpo_core/test',
      'packages/golpo_core/test/lib',
      'app/build/lib',
      'plugins/a/node_modules/b/lib',
      '.claude/worktrees/a/packages/golpo_core/lib',
    ]) {
      expect(_isSkipped(path), isTrue, reason: path);
    }
  });

  // golpo_core.dart exports this file, so a public wrapper of the rule in it
  // would be open to all. A new name is added here on purpose or not at all.
  test('the file of the address offers these names and no others', () {
    final source = _sources()['$_summaries/ai_server_address.dart']!;
    expect(_publicNames(source), [
      'AiServerAddress',
      'AiServerAddress.parse',
      'base',
      'host',
      'isPlainHttp',
      'isLiteral',
      'origin',
      'endpoint',
      'operator', // ==
      'hashCode',
      'toString',
    ]);
  });

  test('a new public name in the file of the address is seen', () {
    for (final added in [
      'bool atHome(List<int> raw) => isHomeNetworkAddress(raw);',
      'const atHome = isHomeNetworkAddress;',
      'final class Home {\n}',
      "export 'home_network.dart';",
      "part 'more.dart';",
      'final class _A {\n  static bool atHome(List<int> raw) => true;\n}',
    ]) {
      expect(_publicNames(added), isNotEmpty, reason: added);
    }
    expect(_publicNames('const _a = 1;\nbool _b(int c) {\n}'), isEmpty);
  });

  test('every way to it is found', () {
    for (final source in [
      "import 'package:golpo_core/summaries_io.dart';",
      "export 'src/summaries/ai_server_client.dart';",
      "import '../../summaries/home_network.dart' as h;",
      'final allowed = isHomeNetworkAddress(raw);',
      'final test = isHomeNetworkAddress;',
      'final make = AiServerClient.new;',
      'final consent = AiServerConsent.givenFor(address);',
      'client.model(name, consent: .givenFor(address));',
      'client.model(name, consent: .consentFromStored(address.origin));',
      'final c = AiServerConsent.consentFromStored(address.origin);',
      'final make = AiServerConsent.givenFor;',
      'final c = connectToAiServer(address, token);',
      'final connect = connectToAiServer;',
      'final c = ref.read(aiServerConnectorProvider)(address, token);',
      'final make = AiServerConsent.consentFromStored;',
      'typedef C = AiServerConsent;\nfinal c = C\n    .givenFor(address);',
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
