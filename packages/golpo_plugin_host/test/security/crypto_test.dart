/// Security tests of `host.crypto` (board task PLG-314; plugin-host-api
/// spec, "Cryptographic helpers"), against real worker isolates, the real
/// QuickJS runtime and the real [PluginCryptoService]:
///
/// - random output never repeats, within a runtime or across two runtimes
///   of the same plugin;
/// - `Math.random` is untouched;
/// - the plugin has no way to seed or observe the generator: `host.crypto`
///   is frozen, has exactly two functions, and every extra argument is
///   refused;
/// - an oversize input is refused from its length, before it is encoded,
///   decoded or hashed;
/// - nothing of these calls reaches the plugin's log, and no error message
///   carries the input.
///
/// The rules themselves are the shared vectors (`cryptoCases` of
/// `host-services.json`, run by `test/services/host_services_vectors_test.dart`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _pluginId = 'org.example.crypto';

const _bundle = r'''
async function search(mode, arg) {
  switch (mode) {
    case 'many': {
      const out = [];
      for (let i = 0; i < arg; i++) out.push(await host.crypto.randomBytes(32));
      return out;
    }
    case 'surface': {
      const before = Math.random;
      const tries = [];
      const attempts = [
        () => host.crypto.randomBytes(32, 'seed'),
        () => host.crypto.randomBytes(32, { seed: 1 }),
        () => host.crypto.randomBytes({ length: 32, seed: 1 }),
        () => host.crypto.sha256('x', 'salt'),
      ];
      for (const f of attempts) {
        try { await f(); tries.push('accepted'); }
        catch (e) { tries.push(e.code + '/' + e.reason); }
      }
      for (const f of [
        () => { host.crypto.seed = 1; },
        () => { host.crypto.randomBytes = () => 'AAAA'; },
        () => { delete host.crypto.sha256; },
        () => Object.setPrototypeOf(host.crypto, {}),
      ]) {
        try { f(); tries.push('no error'); }
        catch (e) { tries.push(e instanceof TypeError ? 'TypeError' : 'other'); }
      }
      await host.crypto.randomBytes(16);
      const r = Math.random();
      return {
        tries,
        keys: Object.keys(host.crypto),
        frozen: Object.isFrozen(host.crypto) &&
                Object.isFrozen(host.crypto.randomBytes) &&
                Object.isFrozen(host.crypto.sha256),
        props: Object.getOwnPropertyNames(host.crypto.randomBytes)
                 .filter((n) => n !== 'length' && n !== 'name'),
        mathRandomSame: Math.random === before,
        mathRandomRange: typeof r === 'number' && r >= 0 && r < 1,
        globalCrypto: typeof globalThis.crypto,
      };
    }
    case 'quiet': {
      const secret = await host.crypto.randomBytes(32);
      const digest = await host.crypto.sha256(secret);
      let refused = null;
      try { await host.crypto.sha256('secret-input-' + 'x'.repeat(70000)); }
      catch (e) { refused = { code: e.code, reason: e.reason, message: e.message }; }
      return { secret, digest, refused };
    }
  }
  return null;
}
async function getDetails(id) { return id; }
''';

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

late Directory _dir;

Future<PluginRuntime> _runtime({PluginLogSink? logSink}) async {
  final file = File('${_dir.path}/plugin.js');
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
    logSink: logSink,
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(runtime.dispose);
  await runtime.load();
  return runtime;
}

HostRequest _request(String member, List<Object?> args) => HostRequest(
  pluginId: _pluginId,
  callId: 1,
  entryPoint: 'search',
  requestId: 1,
  member: member,
  args: List.unmodifiable(args),
  cancellation: HostCallCancellation(),
);

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-crypto-security-');
    File('${_dir.path}/plugin.js').writeAsStringSync(_bundle);
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  test('random output never repeats within or across runtimes of the same '
      'plugin', () async {
    final seen = <String>{};
    var total = 0;
    for (var i = 0; i < 2; i++) {
      final rt = await _runtime();
      final values = (await rt.call('search', ['many', 64]) as List)
          .cast<String>();
      total += values.length;
      seen.addAll(values);
      await rt.dispose();
    }
    expect(total, 128);
    expect(seen, hasLength(128), reason: 'a random value repeated');
  });

  test('Math.random is untouched and the generator can be neither seeded nor '
      'observed', () async {
    final rt = await _runtime();
    expect(await rt.call('search', ['surface']), {
      'tries': [
        ...List.filled(4, 'plugin-fault/invalid-argument'),
        ...List.filled(4, 'TypeError'),
      ],
      'keys': ['randomBytes', 'sha256'],
      'frozen': true,
      'props': <Object?>[],
      'mathRandomSame': true,
      'mathRandomRange': true,
      // The sandbox has no Web Crypto global either.
      'globalCrypto': 'undefined',
    });
  });

  test('nothing of a crypto call reaches the plugin log, and a refusal does '
      'not quote the input', () async {
    final sink = _Sink();
    final rt = await _runtime(logSink: sink);
    final r = (await rt.call('search', ['quiet']))! as Map<String, Object?>;
    final refused = r['refused']! as Map<String, Object?>;
    expect(refused['code'], 'plugin-fault');
    expect(refused['reason'], 'invalid-argument');
    expect(refused['message'] as String, isNot(contains('secret-input')));
    expect(sink.entries, isEmpty);
    await rt.dispose();
    expect(sink.entries, isEmpty);
  });

  group('oversize input is refused before hashing', () {
    Future<HostCallError> refusal(Object? data) async {
      try {
        PluginCryptoService.sha256Call([data]);
      } on HostCallError catch (e) {
        return e;
      }
      fail('the call was accepted');
    }

    test('a string longer than the cap is refused from its length', () async {
      // Over the cap and also malformed (a lone surrogate): the size check
      // comes first, so the string is never scanned or encoded.
      final e = await refusal('\ud800' * (maxCryptoHashInputBytes + 1));
      expect(e.reason, 'invalid-argument');
      expect(e.message, contains('over $maxCryptoHashInputBytes bytes'));
    });

    test('base64 text longer than the cap can decode to is refused from its '
        'length', () async {
      // Not base64 at all: had it been decoded first, the refusal would say so.
      final e = await refusal({'base64': '!' * (maxCryptoHashInputBytes * 2)});
      expect(e.reason, 'invalid-argument');
      expect(e.message, contains('over $maxCryptoHashInputBytes bytes'));
    });

    test('at the cap is accepted, one byte over is not', () async {
      final at = PluginCryptoService.sha256Call([
        'a' * maxCryptoHashInputBytes,
      ]);
      expect(at, isA<String>());
      final e = await refusal('a' * (maxCryptoHashInputBytes + 1));
      expect(e.message, contains('over'));
    });
  });

  test('the worker\'s hasher, which reads the arguments as JSON bytes, answers '
      'and refuses exactly as the plain computation', () {
    final hasher = CryptoHasher();
    String outcome(String Function() hash) {
      try {
        return hash();
      } on HostCallError catch (e) {
        return '${e.code}/${e.reason}: ${e.message}';
      }
    }

    void same(List<Object?> args) {
      final json = utf8.encode(jsonEncode(args));
      expect(
        outcome(() => hasher.sha256(json)),
        outcome(() => PluginCryptoService.sha256Call(args)),
        reason: '${args.length} args, ${json.length} bytes',
      );
    }

    final random = Random(222);
    for (var length = 0; length < 200; length++) {
      final bytes = List.generate(length, (_) => random.nextInt(256));
      final text = base64.encode(bytes);
      same([
        {'base64': text},
      ]);
      // One character changed: often malformed, sometimes other bytes.
      for (final c in ['=', '-', '_', ' ', '%', 'A', '/', '"', r'\', 'é']) {
        final at = random.nextInt(text.length + 1);
        same([
          {'base64': text.replaceRange(at, min(at + 1, text.length), c)},
        ]);
      }
      same([String.fromCharCodes(bytes)]); // controls, quotes, Latin-1
      same([String.fromCharCodes(bytes.map((b) => b % 128))]);
    }
    const cap = maxCryptoHashInputBytes;
    for (final length in [cap - 1, cap, cap + 1, cap + 2, cap + 3, cap * 2]) {
      same(['x' * length]);
      same(['\n' * length]);
      same(['é' * (length ~/ 2)]);
      same([
        {'base64': base64.encode(List.filled(length, 7))},
      ]);
      same(['x' * length, 1]);
    }
    for (final args in <List<Object?>>[
      [],
      [''],
      ['a', 'b'],
      ['漢😀'],
      [null],
      [7],
      [
        ['a'],
      ],
      [<String, Object?>{}],
      [
        {'base64': 1},
      ],
      [
        {'base64': ''},
      ],
      [
        {'base64': 'AAEC', 'more': 1},
      ],
      [
        {'more': 1, 'base64': 'AAEC'},
      ],
      [
        {'base64': 'AAEC'},
        1,
      ],
      [
        {'base64': 'AAEC'},
        {'base64': 'AAEC'},
      ],
    ]) {
      same(args);
    }
  });

  test('random lengths are bounded by policy', () async {
    final router = HostServiceRouter()
      ..addAll(PluginCryptoService().hostMembers);
    for (final bad in [0, maxCryptoRandomBytes + 1, -1, 1.5, '32', null]) {
      await expectLater(
        router.dispatch(_request('crypto.randomBytes', [bad])),
        throwsA(
          isA<HostCallError>()
              .having((e) => e.code, 'code', 'plugin-fault')
              .having((e) => e.reason, 'reason', 'invalid-argument'),
        ),
        reason: '$bad',
      );
    }
  });
}
