// "Acquisition is never initiated from other entry points" (task 4.6; spec
// "Host-confirmed acquisition"; design D8), as a property of the host's own
// source: the only code that names the `acquire` entry point to call it is
// `PluginGateway.acquire`, only that method redeems a `SpendConfirmation`,
// and no host API member lets a plugin start or confirm a spend.
//
// Dart cannot stop host code from calling `PluginScheduler.call(id,
// 'acquire', ...)` directly; this scan is what pins it. Paths are taken
// from this package's root, wherever the test runner starts.
import 'dart:io';
import 'dart:isolate';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// The Dart sources of every host-side library: this package, golpo_core and
/// the app.
final _roots = ['lib', '../golpo_core/lib', '../../app/lib'];

/// Sources keyed by their path from this package's root (`lib/...`,
/// `../golpo_core/lib/...`).
Future<Map<String, String>> _sources() async {
  final barrel = await Isolate.resolvePackageUri(
    Uri.parse('package:golpo_plugin_host/golpo_plugin_host.dart'),
  );
  final packageRoot = barrel!.resolve('..').toFilePath();
  final out = <String, String>{};
  for (final root in _roots) {
    final dir = Directory('$packageRoot$root');
    if (!dir.existsSync()) throw StateError('missing $root');
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      out['$root${path.substring(dir.path.replaceAll(r'\', '/').length)}'] = f
          .readAsStringSync();
    }
  }
  return out;
}

Map<String, int> _counts(Map<String, String> sources, RegExp pattern) => {
  for (final MapEntry(:key, :value) in sources.entries)
    if (pattern.allMatches(value).isNotEmpty)
      key: pattern.allMatches(value).length,
};

void main() {
  late final Map<String, String> sources;
  setUpAll(() async => sources = await _sources());

  test('the sources were found', () {
    expect(sources.keys, contains('lib/src/gateway/plugin_gateway.dart'));
    expect(
      sources.keys.where((p) => p.startsWith('../../app/lib/')),
      isNotEmpty,
    );
  });

  test('only the gateway names the acquire entry point to call it', () {
    final literal = RegExp(r'''['"]acquire['"]''');
    expect(_counts(sources, literal), {
      // The capability's entry-point list (gating, not calling).
      '../golpo_core/lib/src/plugins/entry_points.dart': 1,
      // The per-entry-point deadline table.
      'lib/src/policy.dart': 1,
      // PluginGateway.acquire.
      'lib/src/gateway/plugin_gateway.dart': 1,
      // The refusal of a sign-in during a spend (compares, never calls).
      'lib/src/services/sign_in_service.dart': 1,
    });
    expect(
      sources['lib/src/services/sign_in_service.dart'],
      contains("if (request.entryPoint == 'acquire') {"),
    );
    final gateway = sources['lib/src/gateway/plugin_gateway.dart']!;
    final method = gateway.indexOf(
      'Future<GatewayResult<PluginAcquireResult>> acquire(',
    );
    expect(method, isNonNegative);
    final literalAt = literal.firstMatch(gateway)!.start;
    expect(literalAt, greaterThan(method));
    // Before the next member's doc comment: inside the acquire method.
    expect(gateway.indexOf('\n  ///', method), greaterThan(literalAt));
  });

  test('only PluginGateway.acquire redeems a confirmation', () {
    expect(_counts(sources, RegExp(r'\bredeemForAcquire\s*\(')), {
      'lib/src/gateway/spend_confirmation.dart': 1,
      'lib/src/gateway/plugin_gateway.dart': 1,
    });
  });

  test('no host API member can start, confirm or report a spend', () {
    final spendish = RegExp(
      'acquire|purchase|buy|spend|credit|confirm|owned',
      caseSensitive: false,
    );
    for (final member in hostApiMembers) {
      expect(member.name, isNot(matches(spendish)), reason: '$member');
    }
    // The host service router dispatches plugin-to-host calls by member
    // name; it never names an entry point.
    final router = sources['lib/src/services/host_service_router.dart']!;
    expect(router, isNot(matches(RegExp('acquire|SpendConfirmation'))));
  });
}
