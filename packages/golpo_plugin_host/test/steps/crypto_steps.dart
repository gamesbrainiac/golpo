/// Steps of the `host.crypto` scenarios (board task PLG-314; plugin-host-api
/// spec, "Cryptographic helpers"), run against a real worker isolate, the
/// real QuickJS runtime and the real [PluginCryptoService] behind a
/// [HostServiceRouter], exactly as the app wires a host service.
///
/// The scenario plugin declares only `search` and no permission at all (no
/// network domain, no secure storage, no `account`), so every scenario also
/// shows that `host.crypto` needs none. Its `search(member, args)` calls
/// `host.crypto[member](...args)` and returns `{ ok, value }` or the
/// rejection's `{ code, reason }`; a rejection becomes the scenario's
/// `call.error`, so the generic "the call rejects with plugin-fault reason
/// {string}" step of `storage_steps.dart` reads it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _pluginId = 'org.example.crypto';

const _bundleSource = r'''
async function search(member, args) {
  try {
    return { ok: true, value: await host.crypto[member](...args) };
  } catch (e) {
    return { ok: false, code: e.code, reason: e.reason === undefined ? null : e.reason };
  }
}
async function getDetails(id) { return id; }
''';

Future<PluginRuntime> _plugin(ScenarioContext ctx) async {
  final existing = ctx['crypto.runtime'];
  if (existing is PluginRuntime) return existing;
  final dir = Directory.systemTemp.createTempSync('golpo-crypto-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/plugin.js')..writeAsStringSync(_bundleSource);
  final runtime = PluginRuntime(
    PluginBundle(
      pluginId: _pluginId,
      capabilities: const {PluginCapability.search},
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
      apiVersion: const ApiVersion(1, 0),
      networkDomains: const [],
    ),
    hostDispatcher: HostServiceRouter()
      ..addAll(PluginCryptoService().hostMembers),
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(runtime.dispose);
  await runtime.load();
  ctx['crypto.runtime'] = runtime;
  return runtime;
}

/// Calls `host.crypto[member](...args)` in the plugin. Keeps a success as
/// the scenario's `result` and a rejection as its `call.error`.
Future<Object?> _call(
  ScenarioContext ctx,
  String member,
  List<Object?> args,
) async {
  final runtime = await _plugin(ctx);
  final r = await runtime.call('search', [member, args]);
  expect(r, isA<Map<String, Object?>>());
  r as Map<String, Object?>;
  if (r['ok'] == true) {
    ctx['call.error'] = null;
    ctx['result'] = r['value'];
    return r['value'];
  }
  ctx['result'] = null;
  ctx['call.error'] = HostCallError(
    r['code']! as String,
    'rejected in the plugin',
    reason: r['reason'] as String?,
  );
  return null;
}

/// The bytes of [value], which must be canonical standard base64 text.
List<int> _bytesOf(Object? value) {
  expect(value, isA<String>(), reason: 'not a base64 string: $value');
  final bytes = base64.decode(value! as String);
  expect(base64.encode(bytes), value, reason: 'not canonical base64');
  return bytes;
}

void _noError(ScenarioContext ctx) {
  final error = ctx['call.error'];
  expect(error, isNull, reason: 'the call failed: $error');
}

/// Registers the `host.crypto` steps.
void registerCryptoSteps(StepRegistry registry) {
  registry
    ..define('a plugin with no permissions', (ctx, args) async {
      await _plugin(ctx);
    })
    ..define('a plugin whose manifest declares no network domain, no secure '
        'storage and no account capability', (ctx, args) async {
      final runtime = await _plugin(ctx);
      expect(runtime.bundle.networkDomains, isEmpty);
      expect(runtime.bundle.secureStorage, isFalse);
      expect(runtime.bundle.capabilities, {PluginCapability.search});
    })
    ..define('the plugin calls host.crypto.randomBytes with {int}', (
      ctx,
      args,
    ) async {
      await _call(ctx, 'randomBytes', [args[0]]);
    })
    ..define('the plugin calls host.crypto.randomBytes with {int} twice', (
      ctx,
      args,
    ) async {
      final first = await _call(ctx, 'randomBytes', [args[0]]);
      _noError(ctx);
      final second = await _call(ctx, 'randomBytes', [args[0]]);
      _noError(ctx);
      ctx['crypto.pair'] = [first, second];
    })
    ..define('the plugin calls host.crypto.sha256 with {string}', (
      ctx,
      args,
    ) async {
      await _call(ctx, 'sha256', [args[0]]);
    })
    ..define(
      'it calls host.crypto.randomBytes with {int} and host.crypto.sha256 '
      'with {string}',
      (ctx, args) async {
        final random = await _call(ctx, 'randomBytes', [args[0]]);
        final randomError = ctx['call.error'];
        final digest = await _call(ctx, 'sha256', [args[1]]);
        ctx['crypto.both'] = [random, randomError, digest, ctx['call.error']];
      },
    )
    ..define('it receives the base64 text of {int} bytes', (ctx, args) {
      _noError(ctx);
      expect(_bytesOf(ctx['result']), hasLength(args[0]));
    })
    ..define('the two results differ', (ctx, args) {
      final pair = ctx['crypto.pair']! as List<Object?>;
      expect(_bytesOf(pair[0]), hasLength(32));
      expect(_bytesOf(pair[1]), hasLength(32));
      expect(pair[0], isNot(pair[1]));
    })
    ..define('it receives the base64 text of the digest {string}', (ctx, args) {
      _noError(ctx);
      expect(hexOf(_bytesOf(ctx['result'])), args[0]);
    })
    ..define('both calls succeed', (ctx, args) {
      final both = ctx['crypto.both']! as List<Object?>;
      expect(both[1], isNull, reason: 'randomBytes failed: ${both[1]}');
      expect(both[3], isNull, reason: 'sha256 failed: ${both[3]}');
      expect(_bytesOf(both[0]), hasLength(16));
      // SHA-256 of the empty string (FIPS 180-4 known answer).
      expect(
        hexOf(_bytesOf(both[2])),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });
}
