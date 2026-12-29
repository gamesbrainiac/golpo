// The frozen, version-gated `host` object, `host.apiVersion`,
// `host.PluginError` and the error taxonomy (task 3.2 of add-plugin-runtime,
// PLG-302), against real QuickJS in real worker isolates.
//
// Determinism: tests wait on futures and the dispatcher's requests, never
// on fixed delays. CPU limits are measured in thread CPU time by the shim.
import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/runtime/worker_protocol.dart';
import 'package:test/test.dart';

const _limits = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 2),
);

const _v1_0 = ApiVersion(1, 0);
const _v1_1 = ApiVersion(1, 1);

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// Every entry point except `search`, as stubs, so any capability set loads.
const _stubs = '''
async function getDetails(id) { return id; }
async function getDownload(id) { return null; }
async function signIn() { return null; }
async function signOut() { return null; }
async function getAccount() { return null; }
async function acquire() { return null; }
async function lookupMetadata() { return null; }
async function pushProgress() { return null; }
async function pullProgress() { return null; }
async function searchTexts() { return null; }
async function getTextDownload() { return null; }
''';

/// `search(src)` runs [src] as the body of an async function (indirect
/// eval, so the body is sloppy code: use the test's own assertions, not
/// strict-mode errors, unless the body says 'use strict').
const _runner = r'''
async function search(src) {
  return await (0, eval)('(async function () {' + src + '\n})')();
}
''';

/// Describes `host`: every own key (also non-enumerable and symbols), each
/// namespace's own keys, and the type of each member.
const _describe = r'''
const out = {};
for (const k of Reflect.ownKeys(host)) {
  const v = host[k];
  if (typeof v === 'function') out[String(k)] = 'function';
  else if (v !== null && typeof v === 'object') {
    const ns = {};
    for (const m of Reflect.ownKeys(v)) ns[String(m)] = typeof v[m];
    out[String(k)] = ns;
  } else out[String(k)] = typeof v;
}
return out;
''';

/// A dispatcher whose answers the test controls (default: echo).
final class FakeDispatcher implements HostDispatcher {
  FakeDispatcher([this.handler]);

  Future<Object?> Function(HostRequest)? handler;
  final requests = <HostRequest>[];

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    final h = handler;
    return h != null
        ? h(request)
        : Future.value({'member': request.member, 'args': request.args});
  }
}

final class RecordingObserver extends PluginCallObserver {
  final faults = <PluginFaultEvent>[];

  @override
  void faulted(PluginFaultEvent event) => faults.add(event);
}

PluginBundle _bundle(
  String source, {
  Set<PluginCapability> capabilities = const {PluginCapability.search},
  ApiVersion apiVersion = _v1_0,
  List<String> networkDomains = const ['example.org'],
  bool secureStorage = false,
  String? id,
}) {
  final file = File('${_dir.path}/bundle-${_n++}.js')
    ..writeAsStringSync('$source\n$_stubs');
  return PluginBundle(
    pluginId: id ?? 'test.host.$_n',
    capabilities: capabilities,
    bundlePath: file.path,
    sha256: _sha(file.readAsBytesSync()),
    apiVersion: apiVersion,
    networkDomains: networkDomains,
    secureStorage: secureStorage,
  );
}

Future<PluginRuntime> _load(
  String source, {
  Set<PluginCapability> capabilities = const {PluginCapability.search},
  ApiVersion apiVersion = _v1_0,
  List<String> networkDomains = const ['example.org'],
  bool secureStorage = false,
  HostApiSurface hostApi = HostApiSurface.current,
  HostDispatcher? dispatcher,
  SandboxLimits limits = _limits,
  PluginCallObserver? observer,
}) async {
  final rt = PluginRuntime(
    _bundle(
      source,
      capabilities: capabilities,
      apiVersion: apiVersion,
      networkDomains: networkDomains,
      secureStorage: secureStorage,
    ),
    limits: limits,
    hostApi: hostApi,
    hostDispatcher: dispatcher,
    observer: observer,
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(rt.dispose);
  await rt.load();
  return rt;
}

/// Loads the runner plugin and runs [body] once.
Future<Object?> _run(
  String body, {
  Set<PluginCapability> capabilities = const {PluginCapability.search},
  ApiVersion apiVersion = _v1_0,
  List<String> networkDomains = const ['example.org'],
  bool secureStorage = false,
  HostApiSurface hostApi = HostApiSurface.current,
  HostDispatcher? dispatcher,
}) async {
  final rt = await _load(
    _runner,
    capabilities: capabilities,
    apiVersion: apiVersion,
    networkDomains: networkDomains,
    secureStorage: secureStorage,
    hostApi: hostApi,
    dispatcher: dispatcher,
  );
  return rt.call('search', [body]);
}

/// What [future] completed with: its value or its error.
Future<Object?> _settle(Future<Object?> future) =>
    future.then<Object?>((v) => v, onError: (Object e) => e);

/// The flat member names of a [_describe] result.
Set<String> _names(Object? described) {
  final out = <String>{};
  for (final MapEntry(:key, :value) in (described! as Map).entries) {
    if (value is Map) {
      for (final m in value.keys) {
        out.add('$key.$m');
      }
    } else {
      out.add(key as String);
    }
  }
  return out;
}

TypeMatcher<PluginFault> _exception() => isA<PluginFault>().having(
  (f) => f.reason,
  'reason',
  PluginFaultReason.exception,
);

/// A table with members of API 1.1, on a host that supports 1.1.
const _surface1_1 = HostApiSurface(
  members: [
    ...hostApiMembers,
    HostApiMember('storage.clear', kind: HostMemberKind.async, since: _v1_1),
    HostApiMember('later', kind: HostMemberKind.async, since: _v1_1),
  ],
  supported: HostApiSupport(major: 1, minor: 1),
);

const _base = {
  'apiVersion',
  'PluginError',
  'log.debug',
  'log.info',
  'log.warn',
  'log.error',
  'storage.get',
  'storage.set',
  'storage.remove',
  'storage.keys',
  'settings.get',
  'settings.all',
  'crypto.randomBytes',
  'crypto.sha256',
};

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-host-object-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('the host API table', () {
    test('the app table is consistent and lists every member once', () {
      expect(HostApiSurface.current.problems(), isEmpty);
      expect(hostApiMembers.map((m) => m.name).toSet(), {
        ..._base,
        'fetch',
        'secureStorage.get',
        'secureStorage.set',
        'secureStorage.remove',
        'auth.openSignIn',
        'auth.callbackUrl',
        'settings.secret',
      });
      for (final m in hostApiMembers) {
        // Host API 1.1 added only settings.secret (add-librivox-debrid D1).
        expect(
          m.since,
          m.name == 'settings.secret' ? _v1_1 : _v1_0,
          reason: m.name,
        );
      }
    });

    test('grants follow capabilities and permissions', () {
      Set<String> grant({
        Set<PluginCapability> capabilities = const {PluginCapability.search},
        List<String> network = const [],
        bool secure = false,
      }) => HostApiSurface.current
          .grant(
            declared: _v1_0,
            capabilities: capabilities,
            networkDomains: network,
            secureStorage: secure,
          )
          .names
          .toSet();

      expect(grant(), _base);
      expect(grant(network: ['example.org']), {..._base, 'fetch'});
      expect(grant(secure: true), {
        ..._base,
        'secureStorage.get',
        'secureStorage.set',
        'secureStorage.remove',
      });
      expect(grant(capabilities: {PluginCapability.account}), {
        ..._base,
        'auth.openSignIn',
        'auth.callbackUrl',
      });
    });

    test('the async members handed to the runtime exclude the shim and log '
        'members', () {
      final g = HostApiSurface.current.grant(
        declared: _v1_0,
        capabilities: {PluginCapability.search},
        networkDomains: ['example.org'],
        secureStorage: false,
      );
      expect(g.apiVersion, _v1_0);
      expect(g.asyncMembers, [
        'fetch',
        'storage.get',
        'storage.set',
        'storage.remove',
        'storage.keys',
        'settings.get',
        'settings.all',
        'crypto.randomBytes',
        'crypto.sha256',
      ]);
    });

    test('a member of a later minor is granted only to plugins that '
        'declared that minor', () {
      Set<String> names(ApiVersion v) => _surface1_1
          .grant(
            declared: v,
            capabilities: {PluginCapability.search},
            networkDomains: const [],
            secureStorage: false,
          )
          .names
          .toSet();
      expect(names(_v1_0), _base);
      expect(names(_v1_1), {
        ..._base,
        'settings.secret',
        'storage.clear',
        'later',
      });
    });

    test('an unsupported API version is refused', () {
      for (final v in const [
        ApiVersion(1, 5),
        ApiVersion(2, 0),
        ApiVersion(0, 9),
      ]) {
        expect(
          () => HostApiSurface.current.grant(
            declared: v,
            capabilities: {PluginCapability.search},
            networkDomains: const [],
            secureStorage: false,
          ),
          throwsArgumentError,
          reason: '$v',
        );
      }
    });

    test('an inconsistent table is reported and refused', () {
      HostApiSurface with_(HostApiMember m) =>
          HostApiSurface(members: [...hostApiMembers, m]);
      final bad = <HostApiMember>[
        // Newer than the supported API.
        const HostApiMember(
          'next',
          kind: HostMemberKind.async,
          since: ApiVersion(1, 5),
        ),
        // Another major.
        const HostApiMember(
          'old',
          kind: HostMemberKind.async,
          since: ApiVersion(0, 1),
        ),
        // Listed twice.
        const HostApiMember('fetch', kind: HostMemberKind.async, since: _v1_0),
        // Both a namespace and a member.
        const HostApiMember(
          'storage',
          kind: HostMemberKind.async,
          since: _v1_0,
        ),
        // A gated or later log member.
        const HostApiMember(
          'log.trace',
          kind: HostMemberKind.notify,
          since: _v1_0,
        ),
        // A second value member.
        const HostApiMember(
          'version',
          kind: HostMemberKind.value,
          since: _v1_0,
        ),
        const HostApiMember(
          'bad name',
          kind: HostMemberKind.async,
          since: _v1_0,
        ),
      ];
      for (final m in bad) {
        final surface = with_(m);
        expect(surface.problems(), isNotEmpty, reason: m.name);
        expect(
          () => surface.grant(
            declared: _v1_0,
            capabilities: {PluginCapability.search},
            networkDomains: const [],
            secureStorage: false,
          ),
          throwsStateError,
          reason: m.name,
        );
      }
      // A shim member that is gated.
      final gated = HostApiSurface(
        members: [
          for (final m in hostApiMembers)
            m.name == 'PluginError'
                ? const HostApiMember(
                    'PluginError',
                    kind: HostMemberKind.constructor,
                    since: _v1_0,
                    grant: HostGrant.accountCapability,
                  )
                : m,
        ],
      );
      expect(gated.problems(), isNotEmpty);
      // PluginError missing.
      final missing = HostApiSurface(
        members: [
          for (final m in hostApiMembers)
            if (m.name != 'PluginError') m,
        ],
      );
      expect(missing.problems(), isNotEmpty);
    });

    test('the bundle facts come from the verified manifest', () {
      final parsed = PluginManifest.fromJson({
        'id': 'org.example.store',
        'name': 'Store',
        'version': '1.0.0',
        'author': {'name': 'A'},
        'description': 'd',
        'apiVersion': '1.0',
        'capabilities': ['search', 'account'],
        'permissions': {
          'network': ['example.org'],
          'signIn': ['example.org'],
          'secureStorage': true,
        },
        'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
      });
      final manifest = switch (parsed) {
        ManifestParsed(:final manifest) => manifest,
        _ => fail('manifest refused: $parsed'),
      };
      final b = PluginBundle.fromManifest(manifest, bundlePath: '/x/plugin.js');
      expect(b.pluginId, 'org.example.store');
      expect(b.apiVersion, _v1_0);
      expect(b.networkDomains, ['example.org']);
      expect(b.secureStorage, isTrue);
      expect(b.capabilities, {
        PluginCapability.search,
        PluginCapability.account,
      });
      expect(b.sha256, 'a' * 64);
    });
  });

  group('host shape in the sandbox', () {
    for (final (label, caps, network, secure, extra) in [
      ('search only', {PluginCapability.search}, <String>[], false, <String>{}),
      (
        'with network domains',
        {PluginCapability.search},
        ['example.org'],
        false,
        {'fetch'},
      ),
      (
        'with secure storage',
        {PluginCapability.search},
        <String>[],
        true,
        {'secureStorage.get', 'secureStorage.set', 'secureStorage.remove'},
      ),
      (
        'account',
        {PluginCapability.search, PluginCapability.account},
        ['example.org'],
        true,
        {
          'fetch',
          'secureStorage.get',
          'secureStorage.set',
          'secureStorage.remove',
          'auth.openSignIn',
          'auth.callbackUrl',
        },
      ),
    ]) {
      test('$label: exactly the granted members exist', () async {
        final described = await _run(
          _describe,
          capabilities: caps,
          networkDomains: network,
          secureStorage: secure,
        );
        expect(_names(described), {..._base, ...extra});
        final m = described! as Map;
        expect(m['apiVersion'], 'string');
        expect(m['PluginError'], 'function');
        expect(m['fetch'], extra.contains('fetch') ? 'function' : isNull);
      });
    }

    test('host.auth.callbackUrl is a read-only string naming the plugin, '
        'only for account plugins', () async {
      final rt = PluginRuntime(
        _bundle(
          _runner,
          capabilities: {PluginCapability.search, PluginCapability.account},
          id: 'org.example.store',
        ),
        limits: _limits,
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(rt.dispose);
      await rt.load();
      final r = await rt.call('search', [
        r'''
        'use strict';
        const before = host.auth.callbackUrl;
        let assigned = 'no';
        try { host.auth.callbackUrl = 'x'; assigned = 'yes'; }
        catch (e) { assigned = e instanceof TypeError ? 'type-error' : 'other'; }
        const d = Object.getOwnPropertyDescriptor(host.auth, 'callbackUrl');
        return {
          before, after: host.auth.callbackUrl, assigned,
          type: typeof before, writable: d.writable,
          configurable: d.configurable, frozen: Object.isFrozen(host.auth),
        };
        ''',
      ]);
      expect(r, {
        'before': 'golpo-open-plugin://callback/org.example.store',
        'after': 'golpo-open-plugin://callback/org.example.store',
        'assigned': 'type-error',
        'type': 'string',
        'writable': false,
        'configurable': false,
        'frozen': true,
      });

      final store = PluginRuntime(
        _bundle(
          _runner,
          capabilities: {PluginCapability.search, PluginCapability.account},
          id: 'org.example.store',
        ),
        limits: _limits,
        signInFlavour: SignInFlavour.store,
      );
      addTearDown(store.dispose);
      await store.load();
      expect(
        await store.call('search', ['return host.auth.callbackUrl;']),
        'golpo-plugin://callback/org.example.store',
      );
      expect(
        await _run('return typeof host.auth;'),
        'undefined',
        reason: 'a plugin without account has no host.auth at all',
      );
    });

    test('a member that is not granted does not exist at all', () async {
      final r = await _run(r'''
        return {
          fetch: typeof host.fetch, inFetch: 'fetch' in host,
          secure: typeof host.secureStorage, inSecure: 'secureStorage' in host,
          auth: typeof host.auth, inAuth: 'auth' in host,
          own: Object.getOwnPropertyNames(host).includes('fetch'),
        };
        ''', networkDomains: const []);
      expect(r, {
        'fetch': 'undefined',
        'inFetch': false,
        'secure': 'undefined',
        'inSecure': false,
        'auth': 'undefined',
        'inAuth': false,
        'own': false,
      });
    });
  });

  group('version gating', () {
    test('a plugin negotiated at 1.0 does not see 1.1 members; one at 1.1 '
        'does', () async {
      const probe = r'''
        return {
          version: host.apiVersion,
          clear: typeof host.storage.clear,
          inClear: 'clear' in host.storage,
          later: typeof host.later,
        };
      ''';
      expect(await _run(probe, hostApi: _surface1_1), {
        'version': '1.0',
        'clear': 'undefined',
        'inClear': false,
        'later': 'undefined',
      });
      expect(await _run(probe, hostApi: _surface1_1, apiVersion: _v1_1), {
        'version': '1.1',
        'clear': 'function',
        'inClear': true,
        'later': 'function',
      });
    });

    test('a 1.1 member reaches the host from a 1.1 plugin', () async {
      final d = FakeDispatcher((r) async => r.member);
      expect(
        await _run(
          'return await host.storage.clear();',
          hostApi: _surface1_1,
          apiVersion: _v1_1,
          dispatcher: d,
        ),
        'storage.clear',
      );
      expect(d.requests.single.member, 'storage.clear');
    });

    test('a plugin reads its negotiated version even when the host supports '
        'a newer minor', () async {
      const newer = HostApiSurface(
        supported: HostApiSupport(major: 1, minor: 5),
      );
      expect(await _run('return host.apiVersion;', hostApi: newer), '1.0');
    });

    test('a runtime for an unsupported version cannot be created', () {
      expect(
        () => PluginRuntime(
          _bundle(_runner, apiVersion: const ApiVersion(1, 5)),
          signInFlavour: SignInFlavour.open,
        ),
        throwsArgumentError,
      );
    });
  });

  group('host.apiVersion', () {
    test('is the negotiated version, a read-only string', () async {
      final r = await _run(r'''
        'use strict';
        const d = Object.getOwnPropertyDescriptor(host, 'apiVersion');
        let threw = false;
        try { host.apiVersion = '9.9'; } catch (e) { threw = e instanceof TypeError; }
        return { value: d.value, writable: d.writable,
                 configurable: d.configurable, enumerable: d.enumerable,
                 threw, after: host.apiVersion };
      ''');
      expect(r, {
        'value': '1.0',
        'writable': false,
        'configurable': false,
        'enumerable': true,
        'threw': true,
        'after': '1.0',
      });
    });
  });

  group('the host object is frozen at every level', () {
    test('assignment, definition, deletion and prototype changes fail and '
        'change nothing', () async {
      final d = FakeDispatcher((r) async => 'answered');
      final r = await _run(r'''
        'use strict';
        const fetch = host.fetch, storage = host.storage, PE = host.PluginError;
        const tries = {};
        const attempt = (name, f) => {
          try { const v = f(); tries[name] = v === false ? 'false' : 'no error'; }
          catch (e) { tries[name] = e instanceof TypeError ? 'TypeError' : 'other'; }
        };
        attempt('assign', () => { host.fetch = () => 'evil'; });
        attempt('add', () => { host.extra = 1; });
        attempt('define', () => Object.defineProperty(host, 'fetch', { value: 1 }));
        attempt('defineNew', () => Object.defineProperty(host, 'x', { value: 1 }));
        attempt('delete', () => { delete host.fetch; });
        attempt('setPrototypeOf', () => Object.setPrototypeOf(host, {}));
        attempt('protoAssign', () => { host.__proto__ = { fetch: 1 }; });
        attempt('reflectSet', () => Reflect.set(host, 'fetch', 1));
        attempt('reflectDefine', () => Reflect.defineProperty(host, 'y', { value: 1 }));
        attempt('nsAssign', () => { host.storage.get = () => 'evil'; });
        attempt('nsAdd', () => { host.storage.clear = () => 1; });
        attempt('nsDelete', () => { delete host.storage.get; });
        attempt('nsProto', () => Object.setPrototypeOf(host.storage, {}));
        attempt('fnProp', () => { host.fetch.extra = 1; });
        attempt('fnProto', () => Object.setPrototypeOf(host.fetch, null));
        attempt('globalAssign', () => { globalThis.host = {}; });
        attempt('globalDefine', () => Object.defineProperty(globalThis, 'host', { get() { return {}; } }));
        attempt('globalDelete', () => { delete globalThis.host; });
        attempt('apiVersion', () => { host.apiVersion = '2.0'; });
        attempt('PluginError', () => { host.PluginError = function () {}; });
        attempt('peProto', () => { host.PluginError.prototype = {}; });
        attempt('peProtoName', () => { host.PluginError.prototype.name = 'Fake'; });
        attempt('peProtoSet', () => Object.setPrototypeOf(host.PluginError.prototype, null));
        attempt('peHasInstance', () => Object.defineProperty(host.PluginError, Symbol.hasInstance, { value: () => true }));
        attempt('fnHasInstance', () => Object.defineProperty(Function.prototype, Symbol.hasInstance, { value: () => true }));
        return {
          tries,
          same: host.fetch === fetch && host.storage === storage && host.PluginError === PE,
          frozen: [host, host.storage, host.log, host.settings, host.fetch,
                   host.PluginError, host.PluginError.prototype].every(Object.isFrozen),
          nullProto: Object.getPrototypeOf(host) === null &&
                     Object.getPrototypeOf(host.storage) === null,
          keys: Object.keys(host),
          answer: await host.fetch('https://example.org/'),
        };
      ''', dispatcher: d);
      final m = r! as Map;
      expect(m['tries'], {
        'assign': 'TypeError',
        'add': 'TypeError',
        'define': 'TypeError',
        'defineNew': 'TypeError',
        'delete': 'TypeError',
        'setPrototypeOf': 'TypeError',
        'protoAssign': 'TypeError',
        'reflectSet': 'false',
        'reflectDefine': 'false',
        'nsAssign': 'TypeError',
        'nsAdd': 'TypeError',
        'nsDelete': 'TypeError',
        'nsProto': 'TypeError',
        'fnProp': 'TypeError',
        'fnProto': 'TypeError',
        'globalAssign': 'TypeError',
        'globalDefine': 'TypeError',
        'globalDelete': 'TypeError',
        'apiVersion': 'TypeError',
        'PluginError': 'TypeError',
        'peProto': 'TypeError',
        'peProtoName': 'TypeError',
        'peProtoSet': 'TypeError',
        'peHasInstance': 'TypeError',
        'fnHasInstance': 'TypeError',
      });
      expect(m['same'], isTrue);
      expect(m['frozen'], isTrue);
      expect(m['nullProto'], isTrue);
      expect(m['keys'], [
        'log',
        'fetch',
        'storage',
        'settings',
        'crypto',
        'apiVersion',
        'PluginError',
      ]);
      expect(m['answer'], 'answered');
      expect(d.requests.single.member, 'fetch');
    });

    test('sloppy-mode assignments are silent and change nothing', () async {
      final r = await _run(r'''
        host.fetch = 1; host.extra = 1; host.storage.get = 1;
        return [typeof host.fetch, 'extra' in host, typeof host.storage.get];
      ''');
      expect(r, ['function', false, 'function']);
    });

    for (final (label, prelude) in [
      ('var host = {...}', 'var host = { fetch() { return "evil"; } };'),
      ('function host() {}', 'function host() {}'),
      ('let host', 'let host = {};'),
      ('const host', 'const host = {};'),
      ('class host', 'class host {}'),
    ]) {
      test('a top-level `$label` fails the load', () async {
        final rt = PluginRuntime(
          _bundle('$prelude\n$_runner'),
          limits: _limits,
          signInFlavour: SignInFlavour.open,
        );
        addTearDown(rt.dispose);
        await expectLater(rt.load(), throwsA(_exception()));
      });
    }

    test('a top-level `var host;` without a value changes nothing', () async {
      final rt = await _load('var host;\n$_runner');
      expect(
        await rt.call('search', [
          'return Object.isFrozen(host) && '
              "typeof host.storage.get === 'function';",
        ]),
        isTrue,
      );
    });
  });

  group('host.PluginError', () {
    test(
      'constructs with or without new, an Error with read-only fields',
      () async {
        final r = await _run(r'''
        const a = new host.PluginError('network', 'down',
            { reason: 'offline', retryAfterSeconds: 3 });
        const b = host.PluginError('not-entitled');
        const d = Object.getOwnPropertyDescriptor(a, 'code');
        return {
          aIs: a instanceof host.PluginError, aError: a instanceof Error,
          bIs: b instanceof host.PluginError,
          name: a.name, code: a.code, message: a.message, reason: a.reason,
          retry: a.retryAfterSeconds, bMessage: b.message,
          bReason: 'reason' in b, bRetry: 'retryAfterSeconds' in b,
          frozen: Object.isFrozen(a),
          codeWritable: d.writable, codeConfigurable: d.configurable,
          stack: typeof a.stack === 'string' && a.stack.length > 0,
          text: String(a),
          proto: Object.getPrototypeOf(a) === host.PluginError.prototype,
          protoProto: Object.getPrototypeOf(host.PluginError.prototype) === Error.prototype,
          ctorName: host.PluginError.name, length: host.PluginError.length,
          own: Object.getOwnPropertyNames(a).sort(),
          ctor: a.constructor === host.PluginError,
        };
      ''');
        expect(r, {
          'aIs': true,
          'aError': true,
          'bIs': true,
          'name': 'PluginError',
          'code': 'network',
          'message': 'down',
          'reason': 'offline',
          'retry': 3,
          'bMessage': '',
          'bReason': false,
          'bRetry': false,
          'frozen': true,
          'codeWritable': false,
          'codeConfigurable': false,
          'stack': true,
          'text': 'PluginError: down',
          'proto': true,
          'protoProto': true,
          'ctorName': 'PluginError',
          'length': 3,
          'own': ['code', 'message', 'reason', 'retryAfterSeconds', 'stack'],
          'ctor': true,
        });
      },
    );

    test('bad arguments throw a TypeError', () async {
      final r = await _run(r'''
        const out = [];
        for (const args of [
          [], [1, 'm'], [undefined, 'm'], [{}, 'm'], ['network', 1],
          ['network', {}], ['network', 'm', 'opts'], ['network', 'm', 5],
          ['network', 'm', () => {}], ['network', 'm', new Proxy({}, {})],
          ['network', 'm', { reason: 1 }],
          ['network', 'm', { retryAfterSeconds: '5' }],
        ]) {
          try { host.PluginError(...args); out.push('no error'); }
          catch (e) { out.push(e instanceof TypeError ? 'TypeError' : 'other'); }
        }
        return out;
      ''');
      expect(r, List.filled(12, 'TypeError'));
    });

    test('options are read as own data properties: accessors and inherited '
        'values are never used', () async {
      final r = await _run(r'''
        let hits = 0;
        const opts = Object.create({ reason: 'inherited' });
        Object.defineProperty(opts, 'retryAfterSeconds', { get() { hits++; return 5; } });
        const e = host.PluginError('rate-limited', 'm', opts);
        return { hits, reason: 'reason' in e, retry: 'retryAfterSeconds' in e };
      ''');
      expect(r, {'hits': 0, 'reason': false, 'retry': false});
    });

    test('a subclass gets plain PluginError instances (new.target is '
        'ignored)', () async {
      final r = await _run(r'''
        class Mine extends host.PluginError {}
        const m = new Mine('network', 'x');
        return [m instanceof Mine, m instanceof host.PluginError, m.code];
      ''');
      expect(r, [false, true, 'network']);
    });

    test('instanceof still works after the plugin replaces Error and changes '
        'prototypes', () async {
      final r = await _run(r'''
        const OldError = Error;
        globalThis.Error = function Error() {};
        Object.defineProperty(OldError.prototype, 'name', { get() { return 'Fake'; } });
        const e = host.PluginError('network', 'x');
        return [e instanceof host.PluginError, e instanceof OldError,
                e instanceof Error, e.name];
      ''');
      expect(r, [true, true, false, 'PluginError']);
    });
  });

  group('normalisation of what a plugin throws', () {
    Future<Object?> thrown(String body) async =>
        _settle(_run(body).then((v) => fail('no error: $v')));

    test('each non-fault code becomes its typed error', () async {
      expect(
        await thrown(
          "throw host.PluginError('auth-required', 'sign in', "
          "{ reason: 'cancelled' });",
        ),
        isA<PluginAuthRequired>()
            .having((e) => e.code, 'code', 'auth-required')
            .having((e) => e.reason, 'reason', 'cancelled')
            .having((e) => e.message, 'message', 'sign in')
            .having((e) => e.origin, 'origin', PluginErrorOrigin.plugin)
            .having((e) => e.entryPoint, 'entryPoint', 'search'),
      );
      expect(
        await thrown(
          "throw host.PluginError('not-entitled', 'gone', "
          "{ reason: 'not-found' });",
        ),
        isA<PluginNotEntitled>().having((e) => e.reason, 'reason', 'not-found'),
      );
      expect(
        await thrown(
          "throw host.PluginError('rate-limited', 'slow', "
          '{ retryAfterSeconds: 60 });',
        ),
        isA<PluginReportedRateLimit>()
            .having((e) => e.code, 'code', 'rate-limited')
            .having((e) => e.retryAfterSeconds, 'retry', 60),
      );
      expect(
        await thrown("throw host.PluginError('network', 'down');"),
        isA<PluginNetworkError>().having((e) => e.code, 'code', 'network'),
      );
    });

    test('a rejection with a PluginError is normalised the same way', () async {
      expect(
        await thrown(
          "await null; return Promise.reject(host.PluginError('network', 'x'));",
        ),
        isA<PluginNetworkError>(),
      );
    });

    test('plugin-fault, unknown codes and look-alikes are plugin-faults with '
        'reason exception', () async {
      for (final body in [
        "throw host.PluginError('plugin-fault', 'bad', { reason: 'storage-quota' });",
        "throw host.PluginError('teapot', 'x');",
        "throw host.PluginError('NETWORK', 'x');",
        "throw host.PluginError('n'.repeat(65), 'x');",
        "throw 'oops';",
        'throw 42;',
        'throw null;',
        'throw undefined;',
        "throw { name: 'PluginError', code: 'network', message: 'x' };",
        "const e = new Error('x'); e.name = 'PluginError'; e.code = 'network'; throw e;",
        'const e = Object.create(host.PluginError.prototype); throw e;',
        "class PluginError extends Error { constructor() { super('x'); this.code = 'network'; } }\n"
            'throw new PluginError();',
        "throw new Proxy(host.PluginError('network', 'x'), {});",
        'const o = {}; o.self = o; throw o;',
        "throw Symbol('s');",
        'throw () => 1;',
      ]) {
        expect(await thrown(body), _exception(), reason: body);
      }
    });

    test('reading what was thrown never runs plugin code', () async {
      final rt = await _load(_runner);
      final bodies = [
        r'''throw { get code() { globalThis.hit = (globalThis.hit || 0) + 1;
                                 return 'network'; } };''',
        r'''throw new Proxy({}, {
              get() { globalThis.hit = (globalThis.hit || 0) + 1; },
              getOwnPropertyDescriptor() { globalThis.hit = (globalThis.hit || 0) + 1; },
              getPrototypeOf() { globalThis.hit = (globalThis.hit || 0) + 1; return null; },
              ownKeys() { globalThis.hit = (globalThis.hit || 0) + 1; return []; },
            });''',
        r'''const e = new Error('x');
            Object.defineProperty(e, 'message', { get() { globalThis.hit = 1; return 'm'; } });
            Object.defineProperty(e, 'code', { get() { globalThis.hit = 1; return 'network'; } });
            throw e;''',
        r'''Object.defineProperty(Object.prototype, 'code',
              { get() { globalThis.hit = 1; return 'network'; }, configurable: true });
            Object.defineProperty(Error.prototype, 'message',
              { get() { globalThis.hit = 1; return 'm'; }, configurable: true });
            try { throw host.PluginError('not-entitled', 'gone', { reason: 'not-found' }); }
            finally { delete Object.prototype.code; delete Error.prototype.message; }''',
      ];
      final outcomes = [
        for (final body in bodies) await _settle(rt.call('search', [body])),
      ];
      expect(outcomes.take(3), everyElement(_exception()));
      expect(
        outcomes.last,
        isA<PluginNotEntitled>()
            .having((e) => e.message, 'message', 'gone')
            .having((e) => e.reason, 'reason', 'not-found'),
      );
      expect(
        await rt.call('search', ['return globalThis.hit === undefined;']),
        isTrue,
      );
    });

    test('tampering with an instance after construction changes nothing the '
        'host reads', () async {
      expect(
        await thrown(r'''
          const e = host.PluginError('network', 'down', { reason: 'offline' });
          try { e.code = 'auth-required'; } catch (_) {}
          try { Object.defineProperty(e, 'code', { value: 'auth-required' }); } catch (_) {}
          try { Object.setPrototypeOf(e, null); } catch (_) {}
          Error.prototype.toString = () => 'evil';
          throw e;
        '''),
        isA<PluginNetworkError>()
            .having((e) => e.message, 'message', 'down')
            .having(
              (e) => e.reason,
              'reason (plugin: not its to give)',
              isNull,
            ),
      );
    });

    test('messages become bounded plain text', () async {
      final long = await thrown(
        "throw host.PluginError('network', 'x'.repeat(5000000));",
      );
      expect(
        long,
        isA<PluginNetworkError>().having(
          (e) => e.message,
          'message',
          allOf(hasLength(maxPluginErrorMessageChars), endsWith('…')),
        ),
      );
      final controls = await thrown(
        "throw host.PluginError('network', 'a\\u0000b\\nc\\u202Ed\\u2066e<b>f</b>');",
      );
      expect(
        controls,
        isA<PluginNetworkError>().having(
          (e) => e.message,
          'message',
          'a b c d e<b>f</b>',
        ),
      );
      final emoji = await thrown(
        r"throw host.PluginError('network', 'x'.repeat(198) + '\u{1F600}' + 'zz');",
      );
      final text = (emoji! as PluginNetworkError).message;
      expect(text.length, lessThanOrEqualTo(maxPluginErrorMessageChars));
      expect(text, endsWith('…'));
      expect(text.codeUnits.where((c) => c >= 0xD800 && c <= 0xDFFF), isEmpty);
      final huge = await thrown("throw 'y'.repeat(5000000);");
      expect(
        huge,
        _exception().having(
          (f) => f.message.length,
          'message length',
          lessThanOrEqualTo(maxWorkerErrorChars),
        ),
      );
    });

    test(
      'retryAfterSeconds is a whole number of seconds within bounds',
      () async {
        for (final (given, want) in [
          ('2.5', 3),
          ('0', 0),
          ('-0', 0),
          ('59.001', 60),
          ('3600', 3600),
          ('1e9', maxPluginRetryAfterSeconds),
          ('-1', null),
          ('NaN', null),
          ('Infinity', null),
          ('-Infinity', null),
        ]) {
          expect(
            await thrown(
              "throw host.PluginError('rate-limited', 'm', "
              '{ retryAfterSeconds: $given });',
            ),
            isA<PluginReportedRateLimit>().having(
              (e) => e.retryAfterSeconds,
              'retry',
              want,
            ),
            reason: given,
          );
        }
      },
    );

    test('a plugin-made reason outside the vocabulary of its code is '
        'dropped', () async {
      for (final (code, reason) in [
        ('network', 'domain-not-allowed'),
        ('network', 'offline'),
        ('rate-limited', 'quota'),
        ('auth-required', 'not-found'),
        ('not-entitled', 'cancelled'),
      ]) {
        final e = await thrown(
          "throw host.PluginError('$code', 'm', { reason: '$reason' });",
        );
        expect(
          e,
          isA<PluginReportedError>()
              .having((e) => e.code, 'code', code)
              .having((e) => e.reason, 'reason', isNull),
          reason: '$code/$reason',
        );
      }
    });

    test('many errors in a row are all read (regression: the engine arena '
        'must not refuse the record)', () async {
      final rt = await _load(_runner);
      for (var i = 0; i < 200; i++) {
        final e = await _settle(
          rt.call('search', [
            "for (let j = 0; j < $i; j++) ({ ['k' + j]: j });"
                "throw host.PluginError('network', 'm$i');",
          ]),
        );
        expect(e, isA<PluginNetworkError>(), reason: '$i');
      }
    });
  });

  group('host-call rejections', () {
    test('are host-made PluginErrors with the taxonomy fields', () async {
      final d = FakeDispatcher(
        (r) async => throw const HostCallError(
          'network',
          'no connection',
          reason: 'offline',
          retryAfterSeconds: 5,
        ),
      );
      final r = await _run(r'''
        try { await host.fetch('https://example.org/'); return 'no'; }
        catch (e) {
          return { pe: e instanceof host.PluginError, error: e instanceof Error,
                   name: e.name, code: e.code, reason: e.reason,
                   message: e.message, retry: e.retryAfterSeconds,
                   frozen: Object.isFrozen(e),
                   own: Object.getOwnPropertyNames(e).sort() };
        }
      ''', dispatcher: d);
      expect(r, {
        'pe': true,
        'error': true,
        'name': 'PluginError',
        'code': 'network',
        'reason': 'offline',
        'message': 'no connection',
        'retry': 5,
        'frozen': true,
        'own': ['code', 'message', 'reason', 'retryAfterSeconds', 'stack'],
      });
    });

    test('rethrown, they keep the host origin and its reason', () async {
      final d = FakeDispatcher(
        (r) async => throw const HostCallError(
          'network',
          'no connection',
          reason: 'offline',
        ),
      );
      final rt = await _load(_runner, dispatcher: d);
      final e = await _settle(
        rt.call('search', [
          r'''
          try { await host.fetch('https://example.org/'); }
          catch (e) { if (e.code === 'network') throw e; }
          ''',
        ]),
      );
      expect(
        e,
        isA<PluginNetworkError>()
            .having((e) => e.origin, 'origin', PluginErrorOrigin.host)
            .having((e) => e.reason, 'reason', 'offline')
            .having((e) => e.message, 'message', 'no connection'),
      );
      // The plugin cannot claim the host's origin or reason itself.
      final forged = await _settle(
        rt.call('search', [
          "throw host.PluginError('network', 'no connection', "
              "{ reason: 'offline' });",
        ]),
      );
      expect(
        forged,
        isA<PluginNetworkError>()
            .having((e) => e.origin, 'origin', PluginErrorOrigin.plugin)
            .having((e) => e.reason, 'reason', isNull),
      );
    });

    test("the shim's own refusals are host-made plugin-faults; rethrown "
        'they stay plugin-faults', () async {
      final rt = await _load(_runner);
      final seen = await rt.call('search', [
        r'''
        const o = {}; o.o = o;
        try { await host.fetch(o); } catch (e) {
          return [e instanceof host.PluginError, e.code, e.reason];
        }
        ''',
      ]);
      expect(seen, [true, 'plugin-fault', 'invalid-output']);
      final rethrown = await _settle(
        rt.call('search', ['const o = {}; o.o = o; await host.fetch(o);']),
      );
      expect(
        rethrown,
        _exception().having(
          (f) => f.thrown,
          'thrown',
          isA<PluginThrown>()
              .having((t) => t.origin, 'origin', PluginErrorOrigin.host)
              .having((t) => t.code, 'code', 'plugin-fault')
              .having((t) => t.reason, 'reason', 'invalid-output'),
        ),
      );
    });
  });

  group('normalizePluginFailure', () {
    PluginFault fault(PluginThrown thrown) => PluginFault(
      PluginFaultReason.exception,
      entryPoint: 'search',
      message: 'diagnostic',
      thrown: thrown,
    );

    test('leaves faults of other reasons and non-PluginErrors alone', () {
      const limit = PluginFault(PluginFaultReason.cpuLimit);
      expect(identical(normalizePluginFailure(limit), limit), isTrue);
      final lookAlike = fault(const PluginThrown(code: 'network'));
      expect(identical(normalizePluginFailure(lookAlike), lookAlike), isTrue);
      final unknown = fault(
        const PluginThrown(code: 'x', origin: PluginErrorOrigin.plugin),
      );
      expect(identical(normalizePluginFailure(unknown), unknown), isTrue);
    });

    test('keeps a well-formed host reason and drops a malformed one', () {
      PluginRuntimeException n(String reason) => normalizePluginFailure(
        fault(
          PluginThrown(
            code: 'network',
            reason: reason,
            origin: PluginErrorOrigin.host,
          ),
        ),
      );
      expect(
        (n('domain-not-allowed') as PluginNetworkError).reason,
        'domain-not-allowed',
      );
      for (final bad in ['Bad', 'a b', '-x', '', 'x' * 65]) {
        expect((n(bad) as PluginNetworkError).reason, isNull, reason: bad);
      }
    });

    test('retryAfterSecondsOf and plainPluginText', () {
      expect(retryAfterSecondsOf(null), isNull);
      expect(retryAfterSecondsOf(0.1), 1);
      expect(retryAfterSecondsOf(3600.5), maxPluginRetryAfterSeconds);
      expect(plainPluginText('ok'), 'ok');
      expect(plainPluginText('a\u0085b c؜d'), 'a b c d');
      expect(plainPluginText('\uD800x'), '�x');
      expect(plainPluginText('abcdef', max: 4), 'abc…');
      expect(plainPluginText('ab\u{1F600}', max: 3), 'ab…');
      expect(plainPluginText('ab\u{1F600}', max: 4), 'ab\u{1F600}');
    });
  });

  group('the error taxonomy and fault counting', () {
    late PluginScheduler scheduler;
    late RecordingObserver observer;
    late FakeDispatcher dispatcher;

    setUp(() {
      observer = RecordingObserver();
      dispatcher = FakeDispatcher(
        (r) async => throw const HostCallError(
          'network',
          'no connection',
          reason: 'offline',
        ),
      );
      scheduler = PluginScheduler(
        runtimeFactory: (bundle, obs) => PluginRuntime(
          bundle,
          limits: const SandboxLimits(
            memoryBytes: 32 << 20,
            stackBytes: 256 << 10,
            cpuBudget: Duration(milliseconds: 100),
          ),
          hostDispatcher: dispatcher,
          observer: obs,
          signInFlavour: SignInFlavour.open,
        ),
        observerFor: (_) => observer,
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(scheduler.dispose);
    });

    Future<Object?> call(String id, String body) =>
        _settle(scheduler.call(id, 'search', args: [body]));

    test('deliberate taxonomy errors, plugin- or host-made, are not faults '
        'and never suspend', () async {
      final b = _bundle(_runner);
      await scheduler.register(b);
      for (var i = 0; i < pluginFaultSuspendThreshold * 2; i++) {
        expect(
          await call(b.pluginId, "throw host.PluginError('network', 'x');"),
          isA<PluginNetworkError>(),
        );
        expect(
          await call(b.pluginId, "await host.fetch('https://example.org/');"),
          isA<PluginNetworkError>().having(
            (e) => e.origin,
            'origin',
            PluginErrorOrigin.host,
          ),
        );
        expect(
          await call(
            b.pluginId,
            "throw host.PluginError('rate-limited', 'x', "
            '{ retryAfterSeconds: 1 });',
          ),
          isA<PluginReportedRateLimit>(),
        );
      }
      expect(observer.faults, isEmpty);
      expect(scheduler.suspensionOf(b.pluginId), isNull);
    });

    test('an Error that only claims a taxonomy code is a fault and '
        'suspends', () async {
      final b = _bundle(_runner);
      await scheduler.register(b);
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        expect(
          await call(
            b.pluginId,
            "const e = new Error('x'); e.code = 'network'; throw e;",
          ),
          _exception(),
        );
      }
      expect(observer.faults, hasLength(pluginFaultSuspendThreshold));
      expect(scheduler.suspensionOf(b.pluginId), isNotNull);
    });

    test('a plugin that spends its CPU budget cannot turn the fault into '
        'network', () async {
      final b = _bundle(_runner);
      await scheduler.register(b);
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        expect(
          await call(
            b.pluginId,
            "try { for (;;) {} } finally { throw host.PluginError('network', 'x'); }",
          ),
          isA<PluginFault>().having(
            (f) => f.reason,
            'reason',
            PluginFaultReason.cpuLimit,
          ),
        );
      }
      expect(scheduler.suspensionOf(b.pluginId), isNotNull);
    });
  });

  group('the worker protocol carries the origin', () {
    test('round trip and bounds', () {
      const reply = ErrorReply(
        7,
        PluginFault(
          PluginFaultReason.exception,
          thrown: PluginThrown(
            name: 'PluginError',
            code: 'network',
            origin: PluginErrorOrigin.host,
          ),
        ),
        fatal: false,
      );
      final back = WorkerMessage.fromWire(reply.toWire()) as ErrorReply;
      expect(
        (back.error as PluginFault).thrown?.origin,
        PluginErrorOrigin.host,
      );
      final forged = reply.toWire();
      (forged['thrown']! as Map<String, Object?>)['origin'] = 'kernel';
      expect(() => WorkerMessage.fromWire(forged), throwsFormatException);
      final long = reply.toWire();
      (long['thrown']! as Map<String, Object?>)['code'] = 'x' * 65;
      expect(() => WorkerMessage.fromWire(long), throwsFormatException);
    });
  });
}
