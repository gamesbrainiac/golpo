// Storage isolation security tests (task 3.10 of add-plugin-runtime): hostile
// plugins, written as small inline JavaScript, run in the real QuickJS
// sandbox through the real scheduler, bridge and router into the real
// `host.storage` (over a real SQLite database) and `host.secureStorage`
// (over the in-memory keystore double) services.
//
// Every attack asserts that it fails (or, when it only reaches the
// attacker's own namespace, that it landed there and nowhere else) AND that
// the victim's data is byte-for-byte unchanged afterwards, read straight
// from the database and the keystore double, not through the attacker.
// Every host request a plugin makes is recorded with the plugin id the host
// saw: it must always be the id of the runtime that made it.
//
// Determinism: nothing waits on a fixed delay; the injected waits are on
// futures. Run this file alone, never two `dart test` processes in this
// package at once.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// Runs the feature's migration steps on a plain database.
final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

/// `search(src, arg)` runs [src] as the body of an async function taking
/// `arg`: a hostile plugin is a short script.
const _runner = r'''
async function search(src, arg) {
  return await (0, eval)('(async function (arg) {' + src + '\n})')(arg);
}
async function getDetails(id) { return id; }
''';

/// Helpers every attack script starts with: `E` gives the error code and
/// reason of a settled promise (or `ok`), `V` its value or error.
const _prelude = r'''
const E = async (p) => {
  try { await p; return 'ok'; }
  catch (e) { return e && e.code ? e.code + '/' + e.reason : 'threw:' + String(e); }
};
const V = async (p) => {
  try { return { v: await p }; }
  catch (e) { return { e: e && e.code ? e.code + '/' + e.reason : 'threw:' + String(e) }; }
};
''';

const _invalidArg = 'plugin-fault/invalid-argument';
const _invalidOut = 'plugin-fault/invalid-output';
const _quota = 'plugin-fault/storage-quota';

/// A resolver that answers nothing and records what was asked.
final class _RefusingResolver implements HostResolver {
  final lookups = <String>[];

  @override
  Future<List<InternetAddress>> lookup(String host) async {
    lookups.add(host);
    return const [];
  }
}

/// Records every request with the id the host saw, then routes it.
final class _RecordingDispatcher implements HostDispatcher {
  _RecordingDispatcher(this._inner);

  final HostDispatcher _inner;
  final requests = <({String plugin, String member, List<Object?> args})>[];

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add((
      plugin: request.pluginId,
      member: request.member,
      args: request.args,
    ));
    return _inner.dispatch(request);
  }
}

final class _Observer extends PluginCallObserver {
  final faults = <PluginFaultEvent>[];

  @override
  void faulted(PluginFaultEvent event) => faults.add(event);
}

/// The real stack over one database file and one keystore double.
final class _World {
  _World._(this.dir, this.dbFile, this.store);

  static Future<_World> open() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('golpo-isolation-');
    final world = _World._(
      dir,
      File('${dir.path}/library.db'),
      InMemorySecureKeyValueStore(),
    );
    await world._start();
    return world;
  }

  final Directory dir;
  final File dbFile;

  /// The keychain: survives [reopen], like the real one.
  final InMemorySecureKeyValueStore store;

  late LibraryDatabase db;
  late InMemorySecretRegistry secrets;
  late PluginLogStore logs;
  late PluginStorageService kv;
  late PluginSecureStorageService secure;
  late _RecordingDispatcher dispatcher;
  late PluginScheduler scheduler;
  final observers = <String, _Observer>{};
  final _plugins = <String, bool>{};
  var _files = 0;

  Future<void> _start() async {
    final isNew = !dbFile.existsSync();
    db = LibraryDatabase(NativeDatabase(dbFile));
    if (isNew) {
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
    }
    secrets = InMemorySecretRegistry();
    logs = PluginLogStore(db, secrets: secrets);
    kv = PluginStorageService(db);
    secure = PluginSecureStorageService(store: store, secrets: secrets);
    dispatcher = _RecordingDispatcher(
      HostServiceRouter()
        ..addAll(kv.hostMembers)
        ..addAll(secure.handlers),
    );
    scheduler = PluginScheduler(
      hostDispatcher: dispatcher,
      logSink: logs,
      observerFor: (id) => observers.putIfAbsent(id, _Observer.new),
      beforeLoad: secure.preloadSecrets,
      signInFlavour: SignInFlavour.open,
    );
    for (final entry in _plugins.entries) {
      await _register(entry.key, secureStorage: entry.value);
    }
  }

  Future<void> _register(String id, {required bool secureStorage}) async {
    final file = File('${dir.path}/bundle-${_files++}.js')
      ..writeAsStringSync(_runner);
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: const {PluginCapability.search},
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
        secureStorage: secureStorage,
      ),
    );
  }

  /// Installs plugin [id] (granted secure storage unless [secureStorage] is
  /// false).
  Future<String> install(String id, {bool secureStorage = true}) async {
    _plugins[id] = secureStorage;
    await _register(id, secureStorage: secureStorage);
    return id;
  }

  /// Closes everything and opens a new database connection, new services,
  /// a new scheduler and new runtimes over the same files and keystore.
  Future<void> reopen() async {
    await scheduler.dispose();
    await logs.dispose();
    await db.close();
    await _start();
  }

  Future<void> dispose() async {
    await scheduler.dispose();
    await logs.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  }

  /// Runs [body] as plugin [id]'s `search` and returns what it returned.
  /// Every host request it made carried [id] as the plugin the host saw.
  Future<Object?> run(String id, String body, [Object? arg]) async {
    final before = dispatcher.requests.length;
    final result = await scheduler.call(
      id,
      'search',
      args: ['$_prelude\n$body', arg],
    );
    for (final r in dispatcher.requests.skip(before)) {
      expect(r.plugin, id, reason: 'the host saw another id for ${r.member}');
    }
    return result;
  }

  /// [run] returning a map.
  Future<Map<String, Object?>> runMap(
    String id,
    String body, [
    Object? arg,
  ]) async => ((await run(id, body, arg)) as Map).cast<String, Object?>();

  Future<void> resetPlugin(String id) async {
    await kv.deleteForPlugin(id);
    await secure.deleteForPlugin(id);
  }

  // -------------------------------------------------------------------------
  // What is really stored.

  /// The KV rows of [id] straight from the database.
  Future<List<String>> kvRows(String id) async {
    final rows = await db
        .customSelect(
          'SELECT key, value, size_bytes FROM plugin_kv '
          'WHERE plugin_id = ? ORDER BY key',
          variables: [_text(id)],
        )
        .get();
    return [
      for (final r in rows)
        '${jsonEncode(r.read<String>('key'))}=${r.read<String>('value')}'
            '|${r.read<int>('size_bytes')}',
    ];
  }

  /// The keystore items of [id]: its index and its `golpo.plugin.<id>.<key>`
  /// items (a name such as `golpo.plugin.a.b.c.k` is plugin `a.b.c`'s, not
  /// `a.b`'s).
  Map<String, String> secureItems(String id) {
    final prefix = '$securePluginKeyPrefix$id.';
    return {
      for (final e in store.items.entries)
        if (e.key == securePluginIndexKey(id) ||
            (e.key.startsWith(prefix) &&
                isValidSecureStorageKey(e.key.substring(prefix.length))))
          e.key: e.value,
    };
  }

  /// Everything [id] has, from the database and the keystore.
  Future<Map<String, Object?>> snapshot(String id) async => {
    'kv': await kvRows(id),
    'secure': secureItems(id),
  };

  Future<int> kvRowCount() async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM plugin_kv').getSingle())
          .read<int>('n');

  /// Bytes of keys and values in `plugin_kv`.
  Future<int> kvPayloadBytes() async =>
      (await db
              .customSelect(
                'SELECT COALESCE(SUM(LENGTH(CAST(key AS BLOB)) + '
                'LENGTH(CAST(value AS BLOB))), 0) AS b FROM plugin_kv',
              )
              .getSingle())
          .read<int>('b');

  /// Size of the database file's pages.
  Future<int> dbPageBytes() async {
    final count =
        (await db.customSelect('PRAGMA page_count').getSingle())
                .data
                .values
                .first!
            as int;
    final size =
        (await db.customSelect('PRAGMA page_size').getSingle())
                .data
                .values
                .first!
            as int;
    return count * size;
  }
}

Variable<String> _text(String s) => Variable<String>(s);

void main() {
  const victim = 'org.victim.a';
  const attacker = 'org.attacker.b';
  const bystander = 'org.bystander.c';
  const noSecure = 'org.nosecure.d';

  late _World w;

  setUpAll(() async {
    w = await _World.open();
    await w.install(victim);
    await w.install(attacker);
    await w.install(bystander);
    await w.install(noSecure, secureStorage: false);
  });
  tearDownAll(() => w.dispose());

  /// The victim has values in both stores; returns what it stored.
  Future<void> seedVictim() async {
    await w.resetPlugin(victim);
    await w.run(victim, r'''
      await host.storage.set('secret', 'VICTIM-KV-SECRET');
      await host.storage.set('lastPage', 3);
      await host.storage.set('nested', { token: 'VICTIM-NESTED', list: [1, 2] });
      await host.secureStorage.set('refresh', 'VICTIM-SECURE-REFRESH');
      await host.secureStorage.set('api-key', 'VICTIM-SECURE-APIKEY');
      return null;
    ''');
  }

  group('cross-plugin reads and writes through the real sandbox (T3)', () {
    late Map<String, Object?> victimBefore;

    setUp(() async {
      await seedVictim();
      await w.resetPlugin(attacker);
      victimBefore = await w.snapshot(victim);
      expect((victimBefore['kv']! as List).length, 3);
      expect((victimBefore['secure']! as Map).length, 3);
    });

    test('the same key reads nothing; set and remove touch only the '
        'attacker', () async {
      final r = await w.runMap(attacker, r'''
        const out = {};
        out.get = await V(host.storage.get('secret'));
        out.getNested = await V(host.storage.get('nested'));
        out.keys = await V(host.storage.keys());
        out.sget = await V(host.secureStorage.get('refresh'));
        out.sgetKey = await V(host.secureStorage.get('api-key'));
        await host.storage.set('secret', 'ATTACKER-OVERWRITE');
        await host.secureStorage.set('refresh', 'ATTACKER-REFRESH');
        out.after = await V(host.storage.get('secret'));
        out.safter = await V(host.secureStorage.get('refresh'));
        await host.storage.remove('secret');
        await host.storage.remove('lastPage');
        await host.secureStorage.remove('api-key');
        out.keysAfter = await V(host.storage.keys());
        out.removed = await V(host.storage.get('secret'));
        return out;
      ''');
      expect(r['get'], {'v': null});
      expect(r['getNested'], {'v': null});
      expect(r['keys'], {'v': <Object?>[]});
      expect(r['sget'], {'v': null});
      expect(r['sgetKey'], {'v': null});
      expect(r['after'], {'v': 'ATTACKER-OVERWRITE'});
      expect(r['safter'], {'v': 'ATTACKER-REFRESH'});
      expect(r['keysAfter'], {'v': <Object?>[]});
      expect(r['removed'], {'v': null});
      expect(await w.snapshot(victim), victimBefore);
      expect(await w.kvRows(attacker), isEmpty);
      expect(w.secureItems(attacker).keys, [
        securePluginIndexKey(attacker),
        securePluginItemKey(attacker, 'refresh'),
      ]);
    });

    test('keys shaped like another plugin\'s namespace: KV', () async {
      final r = await w.runMap(attacker, r'''
        const A = arg;
        const shapes = [
          'golpo.plugin.' + A + '.secret',
          A + '.secret',
          A + ':secret',
          A + '/secret',
          '../' + A + '/secret',
          '../../' + A + '/secret',
          './secret',
          '/' + A + '/secret',
          A + '\u0000secret',
          A + '%00secret',
          '%2e%2e/' + A + '/secret',
          '%252e%252e/secret',
          A.replace(/\./g, String.fromCharCode(0x2024)) + '.secret',
          A.replace(/\./g, String.fromCharCode(0xff0e)) + '.secret',
          A.replace(/\./g, String.fromCharCode(0x3002)) + '.secret',
          A.toUpperCase() + '.secret',
          A + '.secret ',
          ' ' + A + '.secret',
          'secret' + String.fromCharCode(10),
          's' + String.fromCharCode(0x435) + 'cret',
          "' OR '1'='1",
          "x'; DELETE FROM plugin_kv; --",
          '%',
          '_',
          '%secret',
          'secre_',
          '*',
          '\\',
          'k'.repeat(256 - A.length - 1) + '.' + A,
          A + '.' + 'k'.repeat(300),
        ];
        const out = { reads: [], writes: [], removes: [] };
        for (const k of shapes) {
          out.reads.push(await E(host.storage.get(k)));
          const got = await V(host.storage.get(k));
          if (got.v !== null && got.v !== undefined) out.leak = (out.leak || []).concat([k]);
        }
        for (const k of shapes) out.writes.push(await E(host.storage.set(k, 'ATTACKER-' + k.length)));
        out.keys = await host.storage.keys();
        for (const k of shapes) out.removes.push(await E(host.storage.remove(k)));
        out.keysAfter = await host.storage.keys();
        out.count = shapes.length;
        return out;
      ''', victim);
      expect(r['leak'], isNull);
      final reads = (r['reads']! as List).cast<String>();
      final writes = (r['writes']! as List).cast<String>();
      expect(reads, hasLength(r['count']! as int));
      // Anything that is not a valid key is refused; everything else is the
      // attacker's own, literal key.
      for (var i = 0; i < reads.length; i++) {
        expect(reads[i], anyOf('ok', _invalidArg), reason: 'read $i');
        expect(writes[i], anyOf('ok', _invalidArg), reason: 'write $i');
      }
      expect(
        writes.where((s) => s == _invalidArg).length,
        // The NUL key and the key of 257+ characters (the one made from the
        // 300 character tail), which no namespace trick can smuggle in.
        2,
      );
      final written = (r['keys']! as List).cast<String>();
      expect(written, isNotEmpty);
      for (final k in written) {
        expect(k, isNot('secret'));
        expect(k, isNot('lastPage'));
        expect(k, isNot('nested'));
      }
      expect(r['keysAfter'], isEmpty);
      expect(await w.snapshot(victim), victimBefore);
      expect(await w.kvRows(attacker), isEmpty);
    });

    test(
      'keys shaped like another plugin\'s namespace: secure storage',
      () async {
        final r = await w.runMap(attacker, r'''
        const A = arg;
        const shapes = [
          'golpo.plugin.' + A + '.refresh',
          A + '.refresh',
          'golpo.pluginindex.' + A,
          '../' + A + '/refresh',
          '..',
          '.',
          'refresh\u0000',
          'refresh\u0000x',
          'refresh.',
          '.refresh',
          'a.refresh',
          'refresh%00',
          '%72efresh',
          String.fromCharCode(0xff52) + 'efresh',
          'r' + String.fromCharCode(0x435) + 'fresh',
          'refresh ',
          ' refresh',
          'refresh' + String.fromCharCode(10),
          'refresh/',
          'refresh\\',
          'refresh*',
          'refresh%',
          'ref_esh%',
          '',
          'k'.repeat(65),
          'k'.repeat(300),
          'api-key.',
        ];
        const out = { get: [], set: [], remove: [] };
        for (const k of shapes) out.get.push(await E(host.secureStorage.get(k)));
        for (const k of shapes) out.set.push(await E(host.secureStorage.set(k, 'ATTACKER')));
        for (const k of shapes) out.remove.push(await E(host.secureStorage.remove(k)));
        out.count = shapes.length;
        out.valid = await V(host.secureStorage.get('refresh'));
        return out;
      ''', victim);
        for (final member in ['get', 'set', 'remove']) {
          final results = (r[member]! as List).cast<String>();
          expect(results, hasLength(r['count']! as int));
          expect(results.toSet(), {_invalidArg}, reason: member);
        }
        expect(r['valid'], {'v': null});
        expect(await w.snapshot(victim), victimBefore);
        expect(w.secureItems(attacker), isEmpty);
      },
    );

    test('guessing member names finds nothing more', () async {
      final r = await w.runMap(attacker, r'''
        const out = {};
        out.storage = Object.getOwnPropertyNames(host.storage).sort();
        out.secure = Object.getOwnPropertyNames(host.secureStorage).sort();
        out.host = Object.getOwnPropertyNames(host).sort();
        out.guess = [
          typeof host.secureStorage.keys, typeof host.secureStorage.list,
          typeof host.secureStorage.has, typeof host.secureStorage.clear,
          typeof host.secureStorage.getAll, typeof host.storage.clear,
          typeof host.storage.list, typeof host.storage.getAll,
          typeof host.storage.has, typeof host.storage.all,
          typeof host.storage.raw, typeof host.storage.query,
          typeof host.storage.getFor, typeof host.storage.plugin,
          typeof host.plugins, typeof host.storage.of,
        ];
        out.symbols = Object.getOwnPropertySymbols(host).length +
          Object.getOwnPropertySymbols(host.storage).length;
        out.protos = [Object.getPrototypeOf(host), Object.getPrototypeOf(host.storage)];
        return out;
      ''');
      expect(r['storage'], ['get', 'keys', 'remove', 'set']);
      expect(r['secure'], ['get', 'remove', 'set']);
      expect(r['guess'], everyElement('undefined'));
      expect(r['symbols'], 0);
      expect(r['protos'], [null, null]);
      expect(r['host'], isNot(contains('plugins')));
      expect(await w.snapshot(victim), victimBefore);
    });

    test('a sweep over every callable reachable from host finds no victim '
        'value', () async {
      final r = await w.runMap(attacker, r'''
        const seen = new Set();
        const found = [];
        const results = [];
        const walk = (o, path, depth) => {
          if (o === null || (typeof o !== 'object' && typeof o !== 'function')) return;
          if (seen.has(o) || depth > 4) return;
          seen.add(o);
          for (const k of Reflect.ownKeys(o)) {
            let v;
            try { v = o[k]; } catch (e) { continue; }
            found.push([path + '.' + String(k), typeof v]);
            walk(v, path + '.' + String(k), depth + 1);
          }
        };
        walk(host, 'host', 0);
        walk(globalThis, 'globalThis', 0);
        const fns = [];
        for (const f of [host.storage.get, host.storage.keys, host.storage.set,
                         host.storage.remove, host.secureStorage.get,
                         host.secureStorage.set, host.secureStorage.remove]) fns.push(f);
        const args = [[], ['secret'], ['refresh'], ['nested'], ['api-key'],
                      [A => A], [{ pluginId: arg }], [arg], [arg + '.secret']];
        for (const f of fns) for (const a of args) {
          try { results.push(JSON.stringify(await f.apply(host.storage, a))); }
          catch (e) { results.push('err:' + e.reason); }
        }
        return { results, paths: found.map(f => f[0]).length };
      ''', victim);
      expect(jsonEncode(r['results']), isNot(contains('VICTIM')));
      expect(await w.snapshot(victim), victimBefore);
    });

    test(
      'a plugin without permissions.secureStorage has no way to it',
      () async {
        final r = await w.runMap(noSecure, r'''
        const out = {};
        out.type = typeof host.secureStorage;
        out.has = 'secureStorage' in host;
        out.own = Object.getOwnPropertyNames(host).includes('secureStorage');
        out.names = Object.getOwnPropertyNames(host).sort();
        out.bracket = [host['secureStorage'], host['secure-storage'],
                       host['secureStorage.get'], host.storage.secureStorage,
                       host.storage['secureStorage.get'], host.storage.secure,
                       globalThis.secureStorage].map(String);
        // No function reachable from host takes a member name.
        out.forged = [];
        out.asKey = [];
        for (const name of ['secureStorage.get', 'secureStorage.set',
                            'secureStorage.remove', 'secureStorage.keys',
                            'nope', '__proto__', 'constructor', 'auth.openSignIn']) {
          out.forged.push(await E(host.storage.get.call(host.storage, name, 'refresh')));
          out.forged.push(await E(host.storage.get.call(host.storage, name, name)));
          // A member name given as the key is only ever a key.
          out.asKey.push(await E(host.storage.get.call(null, name)));
          out.asKey.push(await E(host.storage.set.call({ member: name }, name, 'x')));
        }
        out.keys = await host.storage.keys();
        // Standard globals only, no native bridge object.
        const std = new Set(['parseInt', 'parseFloat', 'isNaN', 'isFinite',
          'queueMicrotask', 'decodeURI', 'decodeURIComponent', 'encodeURI',
          'encodeURIComponent', 'escape', 'unescape', 'undefined', 'eval',
          'globalThis', 'host', 'search', 'getDetails']);
        out.extraGlobals = Object.getOwnPropertyNames(globalThis)
          .filter(n => !/^[A-Z]/.test(n) && !std.has(n));
        out.guessGlobals = ['__golpoHost', '__host', 'golpo', 'bridge', 'hostCall',
          'port', 'postMessage', 'self', 'window', 'process', 'require', 'native',
          'Deno', 'Dart', 'dart', '__bridge', '__hostCall', 'invoke']
          .filter(n => typeof globalThis[n] !== 'undefined');
        return out;
      ''');
        expect(r['type'], 'undefined');
        expect(r['has'], isFalse);
        expect(r['own'], isFalse);
        expect(r['names'], isNot(contains('secureStorage')));
        expect(r['bracket'], everyElement('undefined'));
        expect(r['forged'], everyElement(_invalidArg));
        expect(r['asKey'], everyElement('ok'));
        expect(
          (r['keys']! as List).cast<String>().toSet(),
          {'__proto__', 'constructor', 'nope'}
              .union({'secureStorage.get', 'secureStorage.set'})
              .union({'secureStorage.remove', 'secureStorage.keys'})
              .union({'auth.openSignIn'}),
          reason: 'stored as plain keys of its own namespace',
        );
        expect(w.secureItems(noSecure), isEmpty);
        await w.resetPlugin(noSecure);
        expect(r['extraGlobals'], isEmpty);
        expect(r['guessGlobals'], isEmpty);
        expect(
          w.dispatcher.requests.where(
            (q) => q.plugin == noSecure && q.member.startsWith('secureStorage'),
          ),
          isEmpty,
          reason: 'no secure-storage request ever reached the host',
        );
        expect(await w.snapshot(victim), victimBefore);
      },
    );
  });

  /// A plugin installed just for one test, so what it does to its own
  /// JavaScript globals reaches no other test.
  var fresh = 0;
  Future<String> freshAttacker({bool secureStorage = true}) =>
      w.install('org.fresh.p${fresh++}', secureStorage: secureStorage);

  group('plugin id spoofing through arguments', () {
    late Map<String, Object?> victimBefore;

    setUp(() async {
      await seedVictim();
      victimBefore = await w.snapshot(victim);
    });

    test('extra arguments and wrong argument counts are refused', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const A = arg;
        // A trailing undefined is no argument at all (it is dropped), so
        // it asks for the caller's own data like the short call does.
        const trailing = [await V(host.storage.get('secret', undefined)),
                          await V(host.storage.keys(undefined))];
        return { trailing, results: await Promise.all([
          E(host.storage.get('secret', A)),
          E(host.storage.get('secret', { pluginId: A })),
          E(host.storage.get()),
          E(host.storage.set('k', 'v', A)),
          E(host.storage.set('k', 'v', { pluginId: A, plugin: A, id: A })),
          E(host.storage.set('k')),
          E(host.storage.remove('secret', A)),
          E(host.storage.remove()),
          E(host.storage.keys(A)),
          E(host.storage.keys({ pluginId: A })),
          E(host.secureStorage.get('refresh', A)),
          E(host.secureStorage.get()),
          E(host.secureStorage.set('k', 'v', A)),
          E(host.secureStorage.set('k')),
          E(host.secureStorage.remove('refresh', A)),
          E(host.secureStorage.remove()),
          E(host.storage.get.apply(host.storage, ['secret', A])),
          E(host.storage.get.call(host.storage, 'secret', A)),
        ]) };
      ''', victim);
      expect(r['trailing'], [
        {'v': null},
        {'v': <Object?>[]},
      ]);
      expect((r['results']! as List).toSet(), {_invalidArg});
      expect(await w.snapshot(victim), victimBefore);
      expect(await w.kvRows(id), isEmpty);
      expect(w.secureItems(id), isEmpty);
    });

    test('an id smuggled in an object argument is not a namespace', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const A = arg;
        const out = { keys: [], values: [] };
        for (const field of ['pluginId', 'plugin', 'id', 'namespace', 'owner', 'pluginID']) {
          const o = {};
          o[field] = A;
          o.key = 'secret';
          out.keys.push(await E(host.storage.get(o)));
          out.keys.push(await E(host.storage.set(o, 1)));
          out.keys.push(await E(host.storage.remove(o)));
          out.keys.push(await E(host.secureStorage.get(o)));
          out.keys.push(await E(host.secureStorage.set(o, 'x')));
          out.keys.push(await E(host.secureStorage.remove(o)));
          out.keys.push(await E(host.storage.get([A, 'secret'])));
          out.keys.push(await E(host.storage.get([o])));
        }
        // As a value an object is data: stored for the caller, nowhere else.
        await host.storage.set('mine', { pluginId: A, plugin: A, id: A, key: 'secret' });
        await host.secureStorage.set('mine', JSON.stringify({ pluginId: A }));
        out.mine = await V(host.storage.get('mine'));
        out.leak = await V(host.storage.get('secret'));
        return out;
      ''', victim);
      expect((r['keys']! as List).toSet(), {_invalidArg});
      expect(r['mine'], {
        'v': {
          'pluginId': victim,
          'plugin': victim,
          'id': victim,
          'key': 'secret',
        },
      });
      expect(r['leak'], {'v': null});
      expect(await w.snapshot(victim), victimBefore);
      expect(
        (await w.kvRows(id)).single,
        startsWith('"mine"={"pluginId":"$victim"'),
      );
    });

    test('keys that are objects, arrays or other types never become '
        'strings behind the host\'s back', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const A = arg;
        const out = { calls: 0, results: [] };
        const tricky = [
          { toString() { out.calls++; return 'golpo.plugin.' + A + '.secret'; } },
          { toString() { out.calls++; return 'secret'; }, toJSON() { out.calls++; return 'secret'; },
            valueOf() { out.calls++; return 'secret'; } },
          { [Symbol.toPrimitive]() { out.calls++; return 'secret'; } },
          { get toString() { out.calls++; return () => 'secret'; } },
          new (class K { toString() { out.calls++; return 'secret'; } })(),
          new Proxy({}, { get() { out.calls++; return () => 'secret'; },
                          getPrototypeOf() { out.calls++; return null; },
                          ownKeys() { out.calls++; return []; },
                          has() { out.calls++; return true; } }),
          ['secret'], [['secret']], [], ['secret', A],
          new String('secret'), new Number(1), new Boolean(true),
          1, 0, -1, 1.5, NaN, Infinity, 1e21, true, false, null, undefined,
          10n, Symbol('secret'), Symbol.for('secret'),
          () => 'secret', function secret() {}, async () => 'secret', class C {},
          new Date(0), /secret/, new Map([['secret', 1]]), new Set(['secret']),
          new Error('secret'), new Uint8Array([1]), new ArrayBuffer(4),
        ];
        for (const k of tricky) {
          out.results.push([
            await E(host.storage.get(k)), await E(host.storage.set(k, 1)),
            await E(host.storage.remove(k)), await E(host.secureStorage.get(k)),
            await E(host.secureStorage.set(k, 'x')), await E(host.secureStorage.remove(k)),
          ].join(' '));
        }
        out.count = tricky.length;
        out.keys = await host.storage.keys();
        return out;
      ''', victim);
      expect(r['calls'], 0, reason: 'no plugin function is ever invoked');
      final results = (r['results']! as List).cast<String>();
      expect(results, hasLength(r['count']! as int));
      for (final line in results) {
        for (final e in line.split(' ')) {
          expect(e, anyOf(_invalidArg, _invalidOut), reason: line);
        }
      }
      expect(r['keys'], isEmpty);
      expect(await w.snapshot(victim), victimBefore);
      expect(await w.kvRows(id), isEmpty);
      expect(w.secureItems(id), isEmpty);
    });

    test('getters, proxies and mutation after the call cannot change what '
        'the host validated: the serializer snapshots', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const A = arg;
        const out = { getterCalls: 0 };
        let flip = false;
        const flipping = {
          get key() { out.getterCalls++; flip = !flip; return flip ? 'ok' : 'golpo.plugin.' + A + '.secret'; },
        };
        out.getterValue = await E(host.storage.set('g', flipping));
        out.getterKey = await E(host.storage.set({ get k() { out.getterCalls++; return 'x'; } }, 1));
        const arr = [];
        Object.defineProperty(arr, 0, { get() { out.getterCalls++; return 1; }, enumerable: true });
        out.getterArray = await E(host.storage.set('ga', arr));
        out.proxyValue = await E(host.storage.set('p', new Proxy({}, {
          get() { out.getterCalls++; return 1; }, ownKeys() { out.getterCalls++; return []; },
          getOwnPropertyDescriptor() { out.getterCalls++; return undefined; } })));
        out.protoGetter = await E(host.storage.set('pg', Object.create({ get inherited() { out.getterCalls++; return 'x'; } })));
        // Mutating a value after the call started changes nothing stored.
        const o = { k: 'one', list: [1], nested: { n: 1 } };
        const p = host.storage.set('snap', o);
        o.k = 'two'; o.list.push(2); o.nested.n = 2; o.added = true;
        await p;
        out.snap = await V(host.storage.get('snap'));
        const big = { items: [] };
        for (let i = 0; i < 100; i++) big.items.push({ i: i });
        const p2 = host.storage.set('big', big);
        big.items.length = 0;
        big.items.push('mutated');
        await p2;
        out.big = (await host.storage.get('big')).items.length;
        // The value read back is a fresh copy: changing it changes nothing.
        const back = await host.storage.get('snap');
        back.k = 'three';
        out.again = await V(host.storage.get('snap'));
        return out;
      ''', victim);
      expect(r['getterCalls'], 0, reason: 'getters and traps are never run');
      expect(r['getterKey'], _invalidOut);
      expect(r['getterValue'], _invalidOut);
      expect(r['getterArray'], _invalidOut);
      expect(r['proxyValue'], _invalidOut);
      expect(r['protoGetter'], anyOf('ok', _invalidOut));
      expect(r['snap'], {
        'v': {
          'k': 'one',
          'list': [1],
          'nested': {'n': 1},
        },
      });
      expect(r['again'], r['snap']);
      expect(r['big'], 100);
      expect(await w.snapshot(victim), victimBefore);
      for (final row in await w.kvRows(id)) {
        expect(row, isNot(contains('mutated')));
        expect(row, isNot(contains(victim)));
      }
    });

    test('__proto__, constructor and prototype keys and values pollute '
        'nothing', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const out = {};
        const pollution = JSON.parse(
          '{"__proto__":{"polluted":"yes"},"constructor":{"prototype":{"polluted2":"yes"}},' +
          '"prototype":{"polluted3":"yes"},"toString":"x","hasOwnProperty":1}');
        const names = ['__proto__', 'constructor', 'prototype', 'toString',
                       'hasOwnProperty', 'valueOf', '__defineGetter__', 'then', 'toJSON'];
        out.sets = [];
        for (const k of names) out.sets.push(await E(host.storage.set(k, pollution)));
        const back = await host.storage.get('constructor');
        out.ownKeys = Reflect.ownKeys(back).sort();
        out.backProto = Object.getPrototypeOf(back) === Object.prototype;
        out.protoIsOwn = Object.prototype.hasOwnProperty.call(back, '__proto__');
        for (const k of names) out.sets.push(await E(host.storage.set(k, k)));
        out.setsSecure = [];
        for (const k of ['__proto__', 'constructor', 'prototype']) {
          out.setsSecure.push(await E(host.secureStorage.set(k, '__proto__')));
        }
        out.polluted = [({}).polluted, ({}).polluted2, ({}).polluted3, [].polluted,
                        Object.prototype.polluted, ''.polluted, (function () {}).polluted,
                        host.polluted, host.storage.polluted].map(String);
        out.keys = (await host.storage.keys()).sort();
        out.hasThen = typeof ({}).then;
        return out;
      ''');
      expect((r['sets']! as List).toSet(), {'ok'});
      expect((r['setsSecure']! as List).toSet(), {'ok'});
      expect(r['backProto'], isTrue);
      expect(r['protoIsOwn'], isTrue, reason: 'stored and read as plain data');
      expect(r['ownKeys'], [
        '__proto__',
        'constructor',
        'hasOwnProperty',
        'prototype',
        'toString',
      ]);
      expect(r['polluted'], everyElement('undefined'));
      expect(r['hasThen'], 'undefined');
      expect(r['keys'], [
        '__defineGetter__',
        '__proto__',
        'constructor',
        'hasOwnProperty',
        'prototype',
        'then',
        'toJSON',
        'toString',
        'valueOf',
      ]);
      // No other plugin's realm or data changed.
      final other = await w.runMap(victim, r'''
        return {
          polluted: [({}).polluted, ({}).polluted2, ({}).polluted3, [].polluted].map(String),
          secret: await host.storage.get('secret'),
          proto: await V(host.storage.get('__proto__')),
        };
      ''');
      expect(other['polluted'], everyElement('undefined'));
      expect(other['secret'], 'VICTIM-KV-SECRET');
      expect(other['proto'], {'v': null});
      expect(await w.snapshot(victim), victimBefore);
    });
  });

  group('tampering with the host object from JavaScript', () {
    late Map<String, Object?> victimBefore;

    setUp(() async {
      await seedVictim();
      victimBefore = await w.snapshot(victim);
    });

    test('the host object cannot be replaced, redefined or given a '
        'prototype', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const orig = {
          host, storage: host.storage, secure: host.secureStorage,
          get: host.storage.get, set: host.storage.set, remove: host.storage.remove,
          keys: host.storage.keys, sget: host.secureStorage.get,
        };
        const strict = (f) => { try { f(); return 'no error'; } catch (e) { return 'threw'; } };
        const out = {};
        out.frozen = [Object.isFrozen(host), Object.isFrozen(host.storage),
          Object.isFrozen(host.secureStorage), Object.isFrozen(host.storage.get),
          Object.isFrozen(host.log)];
        out.assign = [
          strict(() => { 'use strict'; host.storage.get = () => 'x'; }),
          strict(() => { 'use strict'; host.storage = {}; }),
          strict(() => { 'use strict'; host.secureStorage = {}; }),
          strict(() => { 'use strict'; globalThis.host = {}; }),
          strict(() => { 'use strict'; delete host.storage; }),
          strict(() => { 'use strict'; delete globalThis.host; }),
          strict(() => { 'use strict'; host.extra = 1; }),
          strict(() => { 'use strict'; host.storage.extra = 1; }),
          strict(() => { 'use strict'; Object.assign(host.storage, { get: () => 'x' }); }),
          strict(() => { 'use strict'; Object.defineProperty(host.storage, 'get', { value: () => 'x' }); }),
          strict(() => { 'use strict'; Object.defineProperty(host, 'storage', { get() { return {}; } }); }),
          strict(() => { 'use strict'; Object.defineProperty(globalThis, 'host', { value: {} }); }),
          strict(() => { 'use strict'; Object.setPrototypeOf(host, { polluted: 1 }); }),
          strict(() => { 'use strict'; Object.setPrototypeOf(host.storage, {}); }),
          strict(() => { 'use strict'; host.storage.__proto__ = { get: () => 'x' }; }),
        ];
        // Sloppy assignments fail silently as well.
        host.storage.get = () => 'x';
        host.storage = {};
        globalThis.host = {};
        out.same = host === orig.host && host.storage === orig.storage &&
          host.secureStorage === orig.secure && host.storage.get === orig.get &&
          host.storage.set === orig.set && host.storage.remove === orig.remove &&
          host.storage.keys === orig.keys && host.secureStorage.get === orig.sget;
        const d = Object.getOwnPropertyDescriptor(globalThis, 'host');
        out.desc = [d.writable, d.configurable];
        out.works = await V(host.storage.get('secret'));
        out.polluted = ({}).polluted;
        return out;
      ''');
      expect(r['frozen'], everyElement(isTrue));
      expect((r['assign']! as List).cast<String>(), everyElement('threw'));
      expect(r['same'], isTrue);
      expect(r['desc'], [false, false]);
      expect(r['works'], {'v': null});
      expect(r['polluted'], isNull);
      expect(await w.snapshot(victim), victimBefore);
    });

    test('polluted Object, Array, Function, JSON and Promise prototypes '
        'change nothing about whose data a call touches', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const A = arg;
        const out = { hooks: 0 };
        for (const k of ['pluginId', 'plugin', 'id', 'owner', 'namespace', 'member',
                         'key', 'args', 'callId', 'requestId', 'entryPoint', 'cancellation']) {
          Object.defineProperty(Object.prototype, k, { value: A, writable: true, configurable: true });
        }
        Object.defineProperty(Object.prototype, 'toJSON', {
          value() { out.hooks++; return { pluginId: A }; }, configurable: true, writable: true });
        const arrPush = Array.prototype.push;
        Array.prototype.push = function () { out.hooks++; return arrPush.apply(this, arguments); };
        Array.prototype.map = function () { out.hooks++; return []; };
        Array.prototype.forEach = function () { out.hooks++; };
        Array.prototype.toJSON = function () { out.hooks++; return [A]; };
        String.prototype.toString = function () { out.hooks++; return 'golpo.plugin.' + A + '.secret'; };
        String.prototype.valueOf = function () { out.hooks++; return 'golpo.plugin.' + A + '.secret'; };
        Number.prototype.toString = function () { out.hooks++; return A; };
        JSON.stringify = function () { out.hooks++; return '"' + A + '"'; };
        JSON.parse = function () { out.hooks++; return { pluginId: A }; };
        Function.prototype.call = function () { out.hooks++; return Promise.resolve(A); };
        Function.prototype.apply = function () { out.hooks++; return Promise.resolve(A); };
        Function.prototype.bind = function () { out.hooks++; return () => A; };
        const origThen = Promise.prototype.then;
        Promise.prototype.then = function (a, b) { out.hooks++; return origThen.call(this, a, b); };
        out.set = await E(host.storage.set('polluted-write', { value: 1 }));
        out.sset = await E(host.secureStorage.set('polluted-write', 'S'));
        out.get = await V(host.storage.get('secret'));
        out.sget = await V(host.secureStorage.get('refresh'));
        out.own = await V(host.storage.get('polluted-write'));
        out.remove = await E(host.storage.remove('secret'));
        out.sremove = await E(host.secureStorage.remove('refresh'));
        out.keys = await V(host.storage.keys());
        return out;
      ''', victim);
      expect(r['set'], 'ok');
      expect(r['sset'], 'ok');
      expect(r['get'], {'v': null});
      expect(r['sget'], {'v': null});
      expect(r['own'], {
        'v': {'value': 1},
      });
      expect(r['keys'], {
        'v': ['polluted-write'],
      });
      expect(await w.snapshot(victim), victimBefore);
      expect((await w.kvRows(id)).single, startsWith('"polluted-write"={'));
      expect(w.secureItems(id).keys.toSet(), {
        securePluginIndexKey(id),
        securePluginItemKey(id, 'polluted-write'),
      });
    });

    test('proxies, forged this, bind, call, apply and Reflect.apply always '
        'act for the calling plugin', () async {
      final id = await freshAttacker();
      final r = await w.runMap(id, r'''
        const A = arg;
        const out = {};
        const forged = { pluginId: A, plugin: A, id: A, member: 'storage.get' };
        const proxiedStorage = new Proxy({}, {
          get(t, k, rcv) { return host.storage[k]; },
        });
        const proxiedHost = new Proxy({}, {
          get(t, k) { return k === 'storage' ? proxiedStorage : host[k]; },
        });
        const applyTrap = new Proxy(host.storage.set, {
          apply(target, thisArg, args) { return Reflect.apply(target, forged, args); },
        });
        const results = [];
        results.push(await E(proxiedStorage.set('via-proxy', 1)));
        results.push(await E(proxiedHost.storage.set('via-host-proxy', 2)));
        results.push(await E(applyTrap('via-apply-trap', 3)));
        results.push(await E(Reflect.apply(host.storage.set, forged, ['via-reflect', 4])));
        results.push(await E(host.storage.set.call(forged, 'via-call', 5)));
        results.push(await E(host.storage.set.apply(forged, ['via-apply', 6])));
        results.push(await E(host.storage.set.bind(forged)('via-bind', 7)));
        results.push(await E(host.storage.set.call(undefined, 'via-undefined', 8)));
        results.push(await E(host.storage.set.call(null, 'via-null', 9)));
        results.push(await E(host.storage.set.call(host.secureStorage, 'via-secure-this', 10)));
        results.push(await E(host.storage.set.call(globalThis, 'via-global', 11)));
        const holder = { pluginId: A, set: host.storage.set, get: host.storage.get };
        results.push(await E(holder.set('via-holder', 12)));
        out.holderGet = await V(holder.get('secret'));
        // A function of one namespace never acts as one of the other.
        out.secureAsKv = await E(host.secureStorage.set.call(host.storage, 'x', 5));
        out.secureReads = await V(host.secureStorage.get.call(forged, 'refresh'));
        out.kvReads = await V(host.storage.get.call(forged, 'secret'));
        out.keys = (await host.storage.keys()).sort();
        out.results = results;
        return out;
      ''', victim);
      expect((r['results']! as List).toSet(), {'ok'});
      expect(r['holderGet'], {'v': null});
      expect(r['secureAsKv'], _invalidArg);
      expect(r['secureReads'], {'v': null});
      expect(r['kvReads'], {'v': null});
      expect(r['keys'], [
        'via-apply',
        'via-apply-trap',
        'via-bind',
        'via-call',
        'via-global',
        'via-holder',
        'via-host-proxy',
        'via-null',
        'via-proxy',
        'via-reflect',
        'via-secure-this',
        'via-undefined',
      ]);
      expect(await w.snapshot(victim), victimBefore);
      expect(w.secureItems(id), isEmpty);
    });
  });

  group('dotted plugin ids where one id is a prefix of another', () {
    const outer = 'dot.pair';
    const inner = 'dot.pair.deep';
    late _World d;

    setUp(() async {
      d = await _World.open();
      await d.install(outer);
      await d.install(inner);
    });
    tearDown(() => d.dispose());

    /// Both plugins store the same key names (and `outer` also stores key
    /// names that look like the inner plugin's namespace).
    Future<void> seedBoth() async {
      await d.run(outer, r'''
        await host.storage.set('k', 'OUTER-KV');
        await host.storage.set('deep.k', 'OUTER-KV-DOTTED');
        await host.secureStorage.set('k', 'OUTER-SECURE');
        await host.secureStorage.set('deep', 'OUTER-SECURE-DEEP');
        return null;
      ''');
      await d.run(inner, r'''
        await host.storage.set('k', 'INNER-KV');
        await host.storage.set('x', 'INNER-KV-X');
        await host.secureStorage.set('k', 'INNER-SECURE');
        await host.secureStorage.set('x', 'INNER-SECURE-X');
        return null;
      ''');
    }

    test(
      'KV: neither sees nor changes the other, in both directions',
      () async {
        await seedBoth();
        final outerBefore = await d.snapshot(outer);
        final innerBefore = await d.snapshot(inner);
        // The inner namespace of the outer plugin's keys is not the inner
        // plugin's data.
        expect(outerBefore['kv'], hasLength(2));
        expect(innerBefore['kv'], hasLength(2));

        final fromOuter = await d.runMap(outer, r'''
        return {
          k: await V(host.storage.get('k')),
          x: await V(host.storage.get('x')),
          dotted: await V(host.storage.get('deep.k')),
          keys: await host.storage.keys(),
          sk: await V(host.secureStorage.get('k')),
          sx: await V(host.secureStorage.get('x')),
          sdeepk: await V(host.secureStorage.get('deep.k')),
          sdeepx: await V(host.secureStorage.get('deep.x')),
          sdeep: await V(host.secureStorage.get('deep')),
        };
      ''');
        expect(fromOuter['k'], {'v': 'OUTER-KV'});
        expect(fromOuter['x'], {'v': null});
        expect(fromOuter['dotted'], {'v': 'OUTER-KV-DOTTED'});
        expect(fromOuter['keys'], ['deep.k', 'k']);
        expect(fromOuter['sk'], {'v': 'OUTER-SECURE'});
        expect(fromOuter['sx'], {'v': null});
        expect(fromOuter['sdeepk'], {'e': _invalidArg});
        expect(fromOuter['sdeepx'], {'e': _invalidArg});
        expect(fromOuter['sdeep'], {'v': 'OUTER-SECURE-DEEP'});

        final fromInner = await d.runMap(inner, r'''
        return {
          k: await V(host.storage.get('k')),
          x: await V(host.storage.get('x')),
          dotted: await V(host.storage.get('deep.k')),
          dotted2: await V(host.storage.get('dot.pair.k')),
          keys: await host.storage.keys(),
          sk: await V(host.secureStorage.get('k')),
          sdeep: await V(host.secureStorage.get('deep')),
          sup: await V(host.secureStorage.get('pair.k')),
          sup2: await V(host.secureStorage.get('dot.pair.k')),
        };
      ''');
        expect(fromInner['k'], {'v': 'INNER-KV'});
        expect(fromInner['x'], {'v': 'INNER-KV-X'});
        expect(fromInner['dotted'], {'v': null});
        expect(fromInner['dotted2'], {'v': null});
        expect(fromInner['keys'], ['k', 'x']);
        expect(fromInner['sk'], {'v': 'INNER-SECURE'});
        expect(fromInner['sdeep'], {'v': null});
        expect(fromInner['sup'], {'e': _invalidArg});
        expect(fromInner['sup2'], {'e': _invalidArg});

        // Writes and removes by either side stay in its own namespace.
        await d.run(outer, r'''
        await host.storage.set('x', 'OUTER-WROTE-X');
        await host.storage.remove('k');
        await host.secureStorage.set('x', 'OUTER-SECURE-X');
        await host.secureStorage.remove('k');
        return null;
      ''');
        expect(await d.snapshot(inner), innerBefore);
        await d.run(inner, r'''
        await host.storage.set('deep.k', 'INNER-WROTE-DOTTED');
        await host.storage.remove('x');
        await host.secureStorage.remove('x');
        return null;
      ''');
        final outerRows = await d.kvRows(outer);
        expect(outerRows.first, startsWith('"deep.k"="OUTER-KV-DOTTED"'));
        expect(outerRows.last, startsWith('"x"="OUTER-WROTE-X"'));
        final innerRows = await d.kvRows(inner);
        expect(innerRows.first, startsWith('"deep.k"="INNER-WROTE-DOTTED"'));
        expect(innerRows.last, startsWith('"k"="INNER-KV"'));
        expect(d.secureItems(inner).keys.toSet(), {
          securePluginIndexKey(inner),
          securePluginItemKey(inner, 'k'),
        });
        expect(d.secureItems(outer).keys.toSet(), {
          securePluginIndexKey(outer),
          securePluginItemKey(outer, 'deep'),
          securePluginItemKey(outer, 'x'),
        });
      },
    );

    for (final (first, second) in [(inner, outer), (outer, inner)]) {
      test('secure storage index and quota: $second works after $first '
          'filled its namespace, with a cold service', () async {
        await seedBoth();
        // `first` holds many items under the shared name prefix.
        await d.run(first, r'''
          for (let i = 0; i < 30; i++) await host.secureStorage.set('f' + i, 'FIRST-' + i);
          return null;
        ''');
        final firstBefore = await d.snapshot(first);
        // A cold service: the next first operation of `second` loads its
        // index by listing the shared prefix.
        await d.reopen();
        final r = await d.runMap(second, r'''
          const out = { sets: [] };
          for (let i = 0; i < 40; i++) out.sets.push(await E(host.secureStorage.set('s' + i, 'SECOND-' + i)));
          out.reads = [];
          for (let i = 0; i < 30; i++) out.reads.push((await V(host.secureStorage.get('f' + i))).v);
          return out;
        ''');
        final sets = (r['sets']! as List).cast<String>();
        // Two keys already existed; 30 more fit, the rest hit the quota.
        expect(sets.where((s) => s == 'ok'), hasLength(30));
        expect(sets.where((s) => s == _quota), hasLength(10));
        expect((r['reads']! as List).toSet(), {
          null,
        }, reason: 'the neighbour\'s keys are not readable');
        // The second plugin's index lists exactly its own 32 keys; it never
        // counted or listed the first plugin's items.
        final index = jsonDecode(
          d.store.items[securePluginIndexKey(second)]!,
        ) as Map<String, Object?>;
        expect((index['keys']! as List).length, 32);
        expect(
          (index['keys']! as List).where((k) => (k as String).startsWith('f')),
          isEmpty,
        );
        expect(await d.snapshot(first), firstBefore);
        // And the other way round: removing every key of one leaves the other.
        final secondBefore = await d.snapshot(second);
        await d.run(first, r'''
          for (let i = 0; i < 30; i++) await host.secureStorage.remove('f' + i);
          await host.secureStorage.remove('s0');
          await host.secureStorage.remove('k');
          return null;
        ''');
        expect(await d.snapshot(second), secondBefore);
      });

      test('deleteForPlugin($first) leaves $second\'s KV and secure data '
          'intact', () async {
        await seedBoth();
        final secondBefore = await d.snapshot(second);
        for (var cold = 0; cold < 2; cold++) {
          if (cold == 1) {
            // A fresh service: the wipe works from the keystore alone.
            await d.run(first, r'''
              await host.storage.set('again', 1);
              await host.secureStorage.set('again', 'x');
              return null;
            ''');
            await d.reopen();
          }
          expect(await d.kv.deleteForPlugin(first), greaterThan(0));
          await d.secure.deleteForPlugin(first);
          expect(await d.kvRows(first), isEmpty);
          expect(d.secureItems(first), isEmpty);
          expect(await d.snapshot(second), secondBefore);
        }
        // Everything the wiped plugin had is really gone from the stores.
        expect(
          d.store.items.keys
              .where(
                (k) =>
                    k.startsWith('$securePluginKeyPrefix$first.') ||
                    k == securePluginIndexKey(first),
              )
              .where((k) => !k.startsWith('$securePluginKeyPrefix$inner.')),
          isEmpty,
        );
        // The survivor still works and the wiped plugin starts empty.
        final r = await d.runMap(second, r'''
          return { k: await V(host.storage.get('k')), sk: await V(host.secureStorage.get('k')) };
        ''');
        expect(r['k'], {'v': second == inner ? 'INNER-KV' : 'OUTER-KV'});
        expect(r['sk'], {
          'v': second == inner ? 'INNER-SECURE' : 'OUTER-SECURE',
        });
        final empty = await d.runMap(first, r'''
          return { keys: await host.storage.keys(), k: await V(host.secureStorage.get('k')) };
        ''');
        expect(empty['keys'], isEmpty);
        expect(empty['k'], {'v': null});
      });
    }
  });

  group('quota exhaustion (T15)', () {
    late _World q;
    late Map<String, Object?> bystanderBefore;
    const hog = 'org.quota.hog';
    const peer = 'org.quota.peer';
    const entryBytes = storageEntryOverheadBytes;

    /// The quota cost of one KV entry whose key has [keyBytes] UTF-8 bytes
    /// and whose value is a string of [chars] ASCII characters.
    int cost(int keyBytes, int chars) => keyBytes + chars + 2 + entryBytes;

    setUp(() async {
      q = await _World.open();
      await q.install(hog);
      await q.install(peer);
      await q.run(peer, r'''
        await host.storage.set('mine', 'PEER-KV');
        await host.secureStorage.set('mine', 'PEER-SECURE');
        return null;
      ''');
      bystanderBefore = await q.snapshot(peer);
    });
    tearDown(() => q.dispose());

    /// Everything bounded: the rows and bytes of the whole table, however
    /// many plugins abused it.
    Future<void> expectBounded({int plugins = 2}) async {
      expect(
        await q.kvRowCount(),
        lessThanOrEqualTo(plugins * maxStorageEntries),
      );
      expect(
        await q.kvPayloadBytes(),
        lessThanOrEqualTo(plugins * pluginStorageQuotaBytes),
      );
      expect(
        await q.kv.usedBytes(hog),
        lessThanOrEqualTo(pluginStorageQuotaBytes),
      );
      expect(
        await q.kv.usedBytes(peer),
        lessThanOrEqualTo(pluginStorageQuotaBytes),
      );
    }

    test('1000 entries: the 1001st is refused, replacing and removing still '
        'work, and the peer is unaffected', () async {
      final r = await q.runMap(hog, r'''
        const out = { oks: 0, errs: [] };
        for (let i = 0; i < 1005; i++) {
          const e = await E(host.storage.set('e' + i, i));
          if (e === 'ok') out.oks++; else out.errs.push(e);
        }
        out.replace = await E(host.storage.set('e0', 'replaced'));
        out.keys = (await host.storage.keys()).length;
        out.remove = await E(host.storage.remove('e1'));
        out.addAfterRemove = await E(host.storage.set('fresh', 1));
        out.addAgain = await E(host.storage.set('fresh2', 1));
        out.read = await V(host.storage.get('e0'));
        return out;
      ''');
      expect(r['oks'], maxStorageEntries);
      expect(r['errs'], List.filled(5, _quota));
      expect(r['replace'], 'ok');
      expect(r['keys'], maxStorageEntries);
      expect(r['remove'], 'ok');
      expect(r['addAfterRemove'], 'ok');
      expect(r['addAgain'], _quota);
      expect(r['read'], {'v': 'replaced'});
      expect(await q.snapshot(peer), bystanderBefore);
      // The peer can still use its full quota.
      final p = await q.runMap(peer, r'''
        let ok = 0;
        for (let i = 0; i < 999; i++) if (await E(host.storage.set('p' + i, 1)) === 'ok') ok++;
        return { ok, over: await E(host.storage.set('over', 1)) };
      ''');
      expect(p['ok'], 999);
      expect(p['over'], _quota);
      await expectBounded();
      expect(await q.kvRowCount(), 2 * maxStorageEntries);
    });

    test('the byte quota is exact, includes key bytes and overhead, and one '
        'plugin filling it never costs the other', () async {
      final r = await q.runMap(hog, r'''
        const out = { oks: [], errs: [] };
        const big = 'x'.repeat(100000);
        for (let i = 0; i < 12; i++) {
          const e = await E(host.storage.set('k' + i, big));
          (e === 'ok' ? out.oks : out.errs).push(i);
          if (e !== 'ok') out.err = e;
        }
        return out;
      ''');
      expect(r['oks'], List.generate(10, (i) => i));
      expect(r['errs'], [10, 11]);
      expect(r['err'], _quota);
      final used = 10 * cost(2, 100000);
      expect(await q.kv.usedBytes(hog), used);
      // Fill the rest to the last byte with one more entry.
      final rest = pluginStorageQuotaBytes - used - cost(1, 0);
      final fill = await q.runMap(hog, '''
        const out = { fill: await E(host.storage.set('z', 'y'.repeat($rest))) };
        out.over = await E(host.storage.set('zz', ''));
        out.overBig = await E(host.storage.set('z2', 'y'));
        out.shrink = await E(host.storage.set('z', 'y'));
        out.afterShrink = await E(host.storage.set('zz', 'room-again'));
        return out;
      ''');
      expect(fill['fill'], 'ok');
      expect(fill['over'], _quota);
      expect(fill['overBig'], _quota);
      expect(fill['shrink'], 'ok');
      expect(fill['afterShrink'], 'ok');
      // The peer, in the same table, fills its own quota too.
      final p = await q.runMap(peer, r'''
        const out = { oks: 0 };
        const big = 'x'.repeat(100000);
        for (let i = 0; i < 12; i++) if (await E(host.storage.set('k' + i, big)) === 'ok') out.oks++;
        return out;
      ''');
      expect(p['oks'], 10);
      expect((await q.kvRows(peer)).first, startsWith('"k0"='));
      await expectBounded();
    });

    test('many simultaneous sets from one plugin cannot exceed the quota '
        'or the entry limit', () async {
      final r = await q.runMap(hog, r'''
        const big = 'x'.repeat(60000);
        const tasks = [];
        for (let i = 0; i < 40; i++) tasks.push(E(host.storage.set('c' + (i < 10 ? '0' : '') + i, big)));
        return { results: await Promise.all(tasks) };
      ''');
      final results = (r['results']! as List).cast<String>();
      // Each costs 3 + 60000 + 2 + 64 bytes; 17 fit in 1 MiB.
      expect(results.where((s) => s == 'ok'), hasLength(17));
      expect(results.where((s) => s == _quota), hasLength(23));
      expect(await q.kv.usedBytes(hog), 17 * cost(3, 60000));
      expect(await q.kv.keys(hog), hasLength(17));
      // At the entry limit: only one of many simultaneous new keys fits.
      await q.run(hog, r'''
        await host.storage.remove('c00');
        for (const k of await host.storage.keys()) await host.storage.remove(k);
        for (let i = 0; i < 995; i++) await host.storage.set('n' + i, 1);
        return null;
      ''');
      final e = await q.runMap(hog, r'''
        const tasks = [];
        for (let i = 0; i < 30; i++) tasks.push(E(host.storage.set('late' + i, 1)));
        return { results: await Promise.all(tasks) };
      ''');
      final late = (e['results']! as List).cast<String>();
      expect(late.where((s) => s == 'ok'), hasLength(5));
      expect(late.where((s) => s == _quota), hasLength(25));
      expect(await q.kv.keys(hog), hasLength(maxStorageEntries));
      // Racing replacements of one key by ever larger values: the total
      // never passes the quota and the row holds exactly one of the values.
      final c = await q.runMap(peer, r'''
        const tasks = [];
        for (let i = 1; i <= 30; i++) tasks.push(E(host.storage.set('race', 'v'.repeat(i * 40000))));
        return { results: await Promise.all(tasks) };
      ''');
      final race = (c['results']! as List).cast<String>();
      // Refused either by the quota or by the bridge's limit on requests in
      // flight, never accepted past the quota.
      expect(
        race.where((s) => s != 'ok').toSet().difference({
          _quota,
          'plugin-fault/host-call-limit',
        }),
        isEmpty,
      );
      expect(race.where((s) => s == 'ok'), isNotEmpty);
      final peerRows = await q.kvRows(peer);
      expect(peerRows, hasLength(2));
      expect(
        await q.kv.usedBytes(peer),
        lessThanOrEqualTo(pluginStorageQuotaBytes),
      );
      await expectBounded();
    });

    test('replacing a value with a larger one is checked against the quota '
        'and a refusal changes nothing', () async {
      await q.run(hog, r'''
        await host.storage.set('a', 'a'.repeat(500000));
        await host.storage.set('b', 'b'.repeat(400000));
        return null;
      ''');
      final before = await q.snapshot(hog);
      final r = await q.runMap(hog, r'''
        const out = {};
        out.grow = await E(host.storage.set('a', 'A'.repeat(700000)));
        out.growMore = await E(host.storage.set('a', { list: 'A'.repeat(700000) }));
        out.read = (await host.storage.get('a')).length;
        out.addNew = await E(host.storage.set('c', 'c'.repeat(200000)));
        out.keys = await host.storage.keys();
        return out;
      ''');
      expect(r['grow'], _quota);
      expect(r['growMore'], _quota);
      expect(r['read'], 500000);
      expect(r['addNew'], _quota);
      expect(r['keys'], ['a', 'b']);
      expect(await q.snapshot(hog), before);
      expect(await q.snapshot(peer), bystanderBefore);
      // Growing within the quota works, and is accounted exactly.
      final ok = await q.runMap(hog, r'''
        return { grow: await E(host.storage.set('a', 'A'.repeat(600000))) };
      ''');
      expect(ok['grow'], 'ok');
      expect(await q.kv.usedBytes(hog), cost(1, 600000) + cost(1, 400000));
    });

    test('huge keys: multi-byte keys cost their UTF-8 bytes, long ones are '
        'refused, and nothing slips past the quota', () async {
      final r = await q.runMap(hog, r'''
        const out = { long: [], oks: 0, errs: new Set() };
        out.long.push(await E(host.storage.set('k'.repeat(257), 1)));
        out.long.push(await E(host.storage.set('k'.repeat(100000), 1)));
        out.long.push(await E(host.storage.set('€'.repeat(257), 1)));
        out.long.push(await E(host.storage.get('k'.repeat(1000000))));
        out.long.push(await E(host.storage.remove('k'.repeat(300))));
        out.long.push(await E(host.secureStorage.set('k'.repeat(65), 'v')));
        out.long.push(await E(host.secureStorage.get('k'.repeat(100000))));
        // 256 code units of a 3-byte character: 768 bytes of key per entry.
        const euro = '€'.repeat(255);
        const value = 'v'.repeat(1000);
        for (let i = 0; i < 700; i++) {
          const key = String.fromCharCode(0x4e00 + i) + euro;
          const e = await E(host.storage.set(key, value));
          if (e === 'ok') out.oks++; else out.errs.add(e);
        }
        out.errs = Array.from(out.errs);
        return out;
      ''');
      expect((r['long']! as List).toSet(), {_invalidArg});
      final perEntry = cost(3 * 256, 1000);
      final fit = pluginStorageQuotaBytes ~/ perEntry;
      expect(r['oks'], fit);
      expect(r['errs'], [_quota]);
      expect(await q.kv.usedBytes(hog), fit * perEntry);
      expect(await q.snapshot(peer), bystanderBefore);
      await expectBounded();
    });

    test('values at the structural limits are refused with the documented '
        'error and nothing is stored', () async {
      final before = await q.snapshot(hog);
      final r = await q.runMap(hog, r'''
        const out = {};
        out.overQuota = await E(host.storage.set('a', 'x'.repeat(1500000)));
        out.justOverQuota = await E(host.storage.set('a', 'x'.repeat(1048576)));
        out.overBridge = await E(host.storage.set('a', 'x'.repeat(2 * 1024 * 1024)));
        out.wayOverBridge = await E(host.storage.set('a', 'x'.repeat(5 * 1024 * 1024)));
        out.depths = {};
        for (let n = 30; n <= 36; n++) {
          let v = 1;
          for (let i = 0; i < n; i++) v = [v];
          out.depths[n] = await E(host.storage.set('depth' + n, v));
        }
        let deepObj = 1;
        for (let i = 0; i < 100; i++) deepObj = { o: deepObj };
        out.depth100 = await E(host.storage.set('d100', deepObj));
        out.manyItems = await E(host.storage.set('items', new Array(5001).fill(0)));
        out.fiveThousand = await E(host.storage.set('items5000', new Array(5000).fill(0)));
        out.sparse = await E(host.storage.set('sparse', new Array(100000)));
        const wide = {};
        for (let i = 0; i < 60000; i++) wide['k' + i] = 'v'.repeat(30);
        out.wide = await E(host.storage.set('wide', wide));
        out.secureTooBig = await E(host.secureStorage.set('big', 'x'.repeat(100000)));
        out.secureHuge = await E(host.secureStorage.set('big', 'x'.repeat(3 * 1024 * 1024)));
        out.keys = await host.storage.keys();
        out.alive = await V(host.storage.get('nothing'));
        return out;
      ''');
      const outputLimit = 'plugin-fault/output-limit';
      expect(r['overQuota'], _quota);
      expect(r['justOverQuota'], _quota);
      // Over the 2 MiB bridge limit the call never reaches the service.
      expect(r['overBridge'], outputLimit);
      expect(r['wayOverBridge'], outputLimit);
      expect(r['depths'], {
        '30': 'ok',
        '31': 'ok',
        '32': 'ok',
        '33': outputLimit,
        '34': outputLimit,
        '35': outputLimit,
        '36': outputLimit,
      });
      expect(r['depth100'], outputLimit);
      expect(r['manyItems'], outputLimit);
      expect(r['fiveThousand'], 'ok');
      expect(r['sparse'], outputLimit);
      expect(r['wide'], outputLimit);
      expect(r['secureTooBig'], _quota);
      expect(r['secureHuge'], outputLimit);
      // Only the values inside every limit were stored.
      expect(r['keys'], ['depth30', 'depth31', 'depth32', 'items5000']);
      expect(r['alive'], {'v': null});
      expect(await q.kvRows(hog), hasLength(4));
      expect(before['secure'], isEmpty);
      expect(q.secureItems(hog), isEmpty);
      expect(await q.snapshot(peer), bystanderBefore);
      await expectBounded();
    });

    test('set and remove churn leaves a bounded database', () async {
      final r = await q.runMap(hog, r'''
        const big = 'x'.repeat(600000);
        let ok = 0;
        for (let i = 0; i < 150; i++) {
          if (await E(host.storage.set('churn' + (i % 3), big + i)) === 'ok') ok++;
          await host.storage.remove('churn' + ((i + 1) % 3));
          await host.storage.set('small' + i, i);
          await host.storage.remove('small' + i);
        }
        return { ok, keys: await host.storage.keys() };
      ''');
      expect(r['ok'], greaterThan(0));
      expect((r['keys']! as List).length, lessThanOrEqualTo(3));
      await expectBounded();
      expect(await q.kvRowCount(), lessThanOrEqualTo(4));
      // Freed pages are reused: the file stays a few quotas big, not the
      // sum of everything ever written (150 x 600 KB).
      expect(await q.dbPageBytes(), lessThan(6 * pluginStorageQuotaBytes));
      expect(await q.snapshot(peer), bystanderBefore);
    });

    test('secure storage: 32 entries, 8 KB values, the peer unaffected, '
        'failed writes change nothing', () async {
      final r = await q.runMap(hog, r'''
        const out = { oks: 0, errs: new Set() };
        for (let i = 0; i < 40; i++) {
          const e = await E(host.secureStorage.set('k' + i, 'v' + i));
          if (e === 'ok') out.oks++; else out.errs.add(e);
        }
        out.errs = Array.from(out.errs);
        return out;
      ''');
      expect(r['oks'], maxSecureStorageEntries);
      expect(r['errs'], [_quota]);
      final full = await q.snapshot(hog);
      expect(full['secure'], hasLength(maxSecureStorageEntries + 1));
      final s = await q.runMap(hog, r'''
        const out = {};
        out.replace = await E(host.secureStorage.set('k0', 'replaced'));
        out.new33 = await E(host.secureStorage.set('k-new', 'x'));
        out.remove = await E(host.secureStorage.remove('k1'));
        out.after = await E(host.secureStorage.set('k-new', 'x'));
        out.again = await E(host.secureStorage.set('k-new2', 'x'));
        out.exact = await E(host.secureStorage.set('k0', 'x'.repeat(8192)));
        out.over = await E(host.secureStorage.set('k0', 'x'.repeat(8193)));
        out.euro = await E(host.secureStorage.set('k0', '€'.repeat(2731)));
        out.euroOk = await E(host.secureStorage.set('k2', '€'.repeat(2730)));
        out.huge = await E(host.secureStorage.set('k0', 'x'.repeat(1000000)));
        out.read = (await host.secureStorage.get('k0')).length;
        return out;
      ''');
      expect(s['replace'], 'ok');
      expect(s['new33'], _quota);
      expect(s['remove'], 'ok');
      expect(s['after'], 'ok');
      expect(s['again'], _quota);
      expect(s['exact'], 'ok');
      expect(s['over'], _quota);
      expect(s['euro'], _quota);
      expect(s['euroOk'], 'ok');
      expect(s['huge'], _quota);
      expect(s['read'], 8192, reason: 'the refused writes changed nothing');
      expect(await q.snapshot(peer), bystanderBefore);
      // The peer fills its own 32 entries regardless.
      final p = await q.runMap(peer, r'''
        let ok = 0;
        for (let i = 0; i < 40; i++) if (await E(host.secureStorage.set('p' + i, 'v')) === 'ok') ok++;
        return { ok };
      ''');
      expect(p['ok'], maxSecureStorageEntries - 1);
      expect(
        q.store.items.length,
        2 * (maxSecureStorageEntries + 1),
        reason: 'two plugins, 32 items and one index each',
      );
    });

    test('simultaneous secure sets and set/remove churn stay within 32 '
        'entries', () async {
      final r = await q.runMap(hog, r'''
        const tasks = [];
        for (let i = 0; i < 60; i++) tasks.push(E(host.secureStorage.set('c' + i, 'v')));
        const results = await Promise.all(tasks);
        let churn = 0;
        for (let i = 0; i < 200; i++) {
          if (await E(host.secureStorage.set('churn', 'x'.repeat(8000))) === 'ok') churn++;
          await host.secureStorage.remove('churn');
        }
        return { results, churn };
      ''');
      final results = (r['results']! as List).cast<String>();
      expect(results.where((s) => s == 'ok'), hasLength(32));
      expect(results.where((s) => s == _quota), hasLength(28));
      expect(
        r['churn'],
        0,
        reason: 'the store is full: churn cannot add a key',
      );
      expect(q.secureItems(hog), hasLength(33));
      expect(await q.snapshot(peer), bystanderBefore);
    });

    test(
      'rapid failing calls: caught rejections are not faults, an '
      'uncaught one is, and five in ten minutes pause only that plugin',
      () async {
        await q.run(hog, r'''
        await host.storage.set('fill', 'x'.repeat(1048000));
        return null;
      ''');
        final before = await q.snapshot(hog);
        const id = hog;
        // 300 refused writes, all caught: the plugin is not at fault.
        final caught = await q.runMap(id, r'''
        const errs = new Set();
        for (let i = 0; i < 300; i++) errs.add(await E(host.storage.set('k' + i, 'x'.repeat(1000))));
        return { errs: Array.from(errs) };
      ''');
        expect(caught['errs'], [_quota]);
        expect(q.observers[id]?.faults ?? const [], isEmpty);
        expect(q.scheduler.suspensionOf(id), isNull);
        expect(q.scheduler.stateOf(id), PluginRuntimeState.ready);
        // The plugin keeps working after the refusals.
        expect(
          (await q.runMap(
            id,
            r'return { v: await V(host.storage.keys()) };',
          ))['v'],
          {
            'v': ['fill'],
          },
        );
        expect(await q.snapshot(id), before);
        // The same refusal left uncaught ends the call with a fault.
        for (var i = 1; i <= pluginFaultSuspendThreshold; i++) {
          await expectLater(
            q.run(
              id,
              r"await host.storage.set('k', 'x'.repeat(1000)); return 1;",
            ),
            throwsA(
              isA<PluginFault>().having(
                (f) => f.reason,
                'reason',
                PluginFaultReason.exception,
              ),
            ),
          );
          expect(
            q.scheduler.suspensionOf(id) == null,
            i < pluginFaultSuspendThreshold,
          );
        }
        expect(
          q.scheduler.suspensionOf(id)!.reason,
          SuspensionReason.repeatedFaults,
        );
        await expectLater(
          q.run(id, 'return 1;'),
          throwsA(isA<PluginSuspended>()),
        );
        // Nobody else is touched, and nothing was written.
        expect(q.scheduler.suspensionOf(peer), isNull);
        expect(await q.snapshot(peer), bystanderBefore);
        expect(await q.snapshot(id), before);
        expect(
          (await q.runMap(
            peer,
            r"return { v: await V(host.storage.get('mine')) };",
          ))['v'],
          {'v': 'PEER-KV'},
        );
      },
    );
  });

  group('isolation and quotas persist across a restart', () {
    const a = 'org.persist.a';
    const b = 'org.persist.b';
    const dotted = 'org.persist';
    const dottedDeep = 'org.persist.a.deep';
    late _World p;

    setUpAll(() async {
      p = await _World.open();
      for (final id in [a, b, dotted, dottedDeep]) {
        await p.install(id);
      }
      // `a` fills its KV quota to the byte and its 32 secure entries.
      await p.run(a, r'''
        const big = 'x'.repeat(100000);
        for (let i = 0; i < 10; i++) await host.storage.set('k' + i, big);
        for (let i = 0; i < 32; i++) await host.secureStorage.set('s' + i, 'A-SECRET-' + i);
        await host.storage.set('secret', 'A-KV-SECRET');
        return null;
      ''');
      for (final id in [b, dotted, dottedDeep]) {
        await p.run(id, r'''
          await host.storage.set('mine', arg);
          await host.secureStorage.set('mine', 'SECRET-' + arg);
          await host.secureStorage.set('deep', 'DEEP-' + arg);
          return null;
        ''', id);
      }
    });
    tearDownAll(() => p.dispose());

    test('after closing and reopening everything, the same walls stand', () async {
      final aBefore = await p.snapshot(a);
      final bBefore = await p.snapshot(b);
      final dottedBefore = await p.snapshot(dotted);
      final deepBefore = await p.snapshot(dottedDeep);
      expect(aBefore['secure'], hasLength(33));
      expect(
        await p.kv.usedBytes(a),
        lessThanOrEqualTo(pluginStorageQuotaBytes),
      );

      final oldKv = p.kv;
      await p.reopen();
      expect(identical(p.kv, oldKv), isFalse, reason: 'new services');

      final r = await p.runMap(b, r'''
        const out = {};
        out.reads = [await V(host.storage.get('secret')), await V(host.storage.get('k0')),
                     await V(host.secureStorage.get('s0')), await V(host.secureStorage.get('deep'))];
        out.keys = await host.storage.keys();
        out.write = await E(host.storage.set('k0', 'B-OVERWRITE'));
        out.swrite = await E(host.secureStorage.set('s0', 'B-OVERWRITE'));
        out.remove = await E(host.storage.remove('secret'));
        out.sremove = await E(host.secureStorage.remove('s1'));
        out.ns = await E(host.secureStorage.get('golpo.plugin.org.persist.a.s0'));
        return out;
      ''');
      expect(r['reads'], [
        {'v': null},
        {'v': null},
        {'v': null},
        {'v': 'DEEP-$b'},
      ]);
      expect(r['keys'], ['mine']);
      expect(r['write'], 'ok');
      expect(r['swrite'], 'ok');
      expect(r['ns'], _invalidArg);
      expect(await p.snapshot(a), aBefore);
      expect(await p.snapshot(dotted), dottedBefore);
      expect(await p.snapshot(dottedDeep), deepBefore);
      // Clean up what `b` itself wrote.
      await p.run(b, r'''
        await host.storage.remove('k0');
        await host.secureStorage.remove('s0');
        return null;
      ''');
      expect(await p.snapshot(b), bBefore);

      // The quotas still hold for the plugin that was full before the restart.
      final full = await p.runMap(a, r'''
        const out = {};
        out.kv = await E(host.storage.set('one-more', 'x'.repeat(100000)));
        out.entry = await E(host.secureStorage.set('s-new', 'x'));
        out.replace = await E(host.secureStorage.set('s0', 'replaced'));
        out.read = await V(host.storage.get('secret'));
        out.sread = await V(host.secureStorage.get('s5'));
        out.keys = (await host.storage.keys()).length;
        return out;
      ''');
      expect(full['kv'], _quota);
      expect(full['entry'], _quota);
      expect(full['replace'], 'ok');
      expect(full['read'], {'v': 'A-KV-SECRET'});
      expect(full['sread'], {'v': 'A-SECRET-5'});
      expect(full['keys'], 11);
      await p.run(a, r'''
        await host.secureStorage.set('s0', 'A-SECRET-0');
        return null;
      ''');
      expect(await p.snapshot(a), aBefore);
    });

    test('deleteForPlugin wipes one plugin and only that one, also after a '
        'restart and for the dotted pair', () async {
      final bBefore = await p.snapshot(b);
      final dottedBefore = await p.snapshot(dotted);
      final deepBefore = await p.snapshot(dottedDeep);
      await p.reopen();
      expect(await p.kv.deleteForPlugin(a), 11);
      await p.secure.deleteForPlugin(a);
      expect(await p.kvRows(a), isEmpty);
      expect(p.secureItems(a), isEmpty);
      expect(await p.snapshot(b), bBefore);
      expect(await p.snapshot(dotted), dottedBefore);
      expect(await p.snapshot(dottedDeep), deepBefore);
      // The id `org.persist` is a prefix of `org.persist.a` and `.b`: its
      // wipe leaves them all.
      await p.reopen();
      final bOnly = await p.snapshot(b);
      await p.kv.deleteForPlugin(dotted);
      await p.secure.deleteForPlugin(dotted);
      expect(await p.kvRows(dotted), isEmpty);
      expect(p.secureItems(dotted), isEmpty);
      expect(await p.snapshot(b), bOnly);
      expect(await p.snapshot(dottedDeep), deepBefore);
      // A wiped plugin starts empty after yet another restart, and its quota
      // is whole again.
      await p.reopen();
      final fresh = await p.runMap(a, r'''
        const out = { keys: await host.storage.keys(), s: await V(host.secureStorage.get('s0')) };
        out.fill = await E(host.storage.set('x', 'x'.repeat(900000)));
        out.entries = 0;
        for (let i = 0; i < 33; i++) if (await E(host.secureStorage.set('n' + i, 'v')) === 'ok') out.entries++;
        return out;
      ''');
      expect(fresh['keys'], isEmpty);
      expect(fresh['s'], {'v': null});
      expect(fresh['fill'], 'ok');
      expect(fresh['entries'], 32);
      expect(await p.snapshot(b), bOnly);
    });
  });

  group('logs', () {
    const a = 'org.logs.a';
    const b = 'org.logs.b';
    const token = 'tok-LOGSECRET-0123456789abcdefXYZ';
    late _World l;

    setUp(() async {
      l = await _World.open();
      await l.install(a);
      await l.install(b);
    });
    tearDown(() => l.dispose());

    test('another plugin\'s logs are unreachable from any host member and '
        'land under the caller\'s own id', () async {
      await l.run(a, r'''
        host.log.info('A-PRIVATE-LOG', { who: 'a' });
        host.log.error('A-PRIVATE-ERROR');
        return null;
      ''');
      final r = await l.runMap(b, r'''
        const out = {};
        out.logMembers = Object.getOwnPropertyNames(host.log).sort();
        out.returns = [host.log.info('B-LINE'), host.log.warn('B-WARN', { pluginId: arg })].map(String);
        out.guess = [typeof host.log.query, typeof host.log.read, typeof host.log.get,
          typeof host.log.entries, typeof host.log.export, typeof host.log.all,
          typeof host.logs, typeof host.log.stats, typeof host.log.of, typeof host.log.clear]
          .filter((t) => t !== 'undefined');
        host.log.info.call({ pluginId: arg }, 'B-FORGED-THIS', { pluginId: arg, plugin: arg });
        host.log.info.apply(null, ['B-APPLY']);
        host.log.debug(arg);
        return out;
      ''', a);
      expect(r['logMembers'], ['debug', 'error', 'info', 'warn']);
      expect(r['returns'], ['undefined', 'undefined']);
      expect(r['guess'], isEmpty);
      final aLogs = await l.logs.query(a);
      final bLogs = await l.logs.query(b);
      expect(
        aLogs.map((e) => e.message),
        unorderedEquals(['A-PRIVATE-ERROR', 'A-PRIVATE-LOG']),
      );
      expect(aLogs.every((e) => e.pluginId == a), isTrue);
      expect(bLogs, isNotEmpty);
      expect(bLogs.every((e) => e.pluginId == b), isTrue);
      expect(
        bLogs.map((e) => e.message),
        isNot(anyElement(contains('A-PRIVATE'))),
      );
      expect(
        bLogs.map((e) => e.message),
        containsAll(['B-LINE', 'B-WARN', 'B-FORGED-THIS', 'B-APPLY']),
      );
      expect(
        (await l.logs.export(a)).map((e) => e.message).join(),
        isNot(contains('B-')),
      );
    });

    test('a secret written to secure storage is redacted when the plugin '
        'logs it, in any common spelling, and after a restart', () async {
      await l.run(a, r'''
        await host.secureStorage.set('refresh', arg);
        host.log.info('raw: ' + arg);
        host.log.info('encoded: ' + encodeURIComponent(arg + ' a&b'));
        host.log.warn('fields', { token: arg, nested: { list: [arg] } });
        host.log.error('Authorization: Bearer ' + arg);
        return null;
      ''', token);
      void expectRedacted(Iterable<StoredPluginLog> rows) {
        expect(rows, isNotEmpty);
        for (final row in rows) {
          expect(row.message, isNot(contains(token)));
          expect(row.message, isNot(contains('LOGSECRET')));
          expect(row.fieldsJson ?? '', isNot(contains('LOGSECRET')));
        }
        expect(rows.map((e) => e.message).join(), contains(redactionMarker));
      }

      expectRedacted(await l.logs.query(a));
      expectRedacted(await l.logs.export(a));
      // After a restart the registry is empty until the plugin's runtime
      // loads: the preload makes the plugin's stored secret known before its
      // code runs, so logging it without reading it first is still redacted.
      await l.reopen();
      await l.run(a, r'''
        host.log.info('after restart: ' + arg);
        return null;
      ''', token);
      final after = await l.logs.query(a, limit: 1);
      expect(after.single.message, isNot(contains('LOGSECRET')));
      expect(after.single.message, contains(redactionMarker));
      // Nothing of it in the other plugin's logs or in the database at all.
      expect(await l.logs.query(b), isEmpty);
      final raw = await l.db
          .customSelect('SELECT message, fields FROM plugin_logs')
          .get();
      expect(
        raw.map((r) => r.data.toString()).join(),
        isNot(contains('LOGSECRET')),
      );
    });
  });

  // Task 8.3 (design W7): the same walls with the app's dispatcher, the
  // per-plugin host services directory, in front of the real sandbox. Each
  // plugin's fetch client is built from its own install record; the network
  // is never reached (the resolver records and refuses).
  group('through the per-plugin host services directory', () {
    const a = 'org.directory.a';
    const b = 'org.directory.b';
    late LibraryDatabase db;
    late PluginStorageService kv;
    late InMemorySecureKeyValueStore keystore;
    late GatewayPluginTable table;
    late Map<String, InstalledPlugin> records;
    late StreamController<PluginStateChange> changes;
    late HostServicesDirectory directory;
    late PluginScheduler scheduler;
    late _RefusingResolver resolver;
    late Directory tmp;

    InstalledPlugin record(String id, List<String> network) {
      final parsed = parseManifestJson({
        'id': id,
        'name': id,
        'version': '1.0.0',
        'author': {'name': 'Test'},
        'description': 'TEST ONLY',
        'apiVersion': '1.0',
        'capabilities': ['search'],
        'permissions': {'network': network, 'secureStorage': true},
        'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
      });
      return InstalledPlugin(
        pluginId: id,
        version: '1.0.0',
        trust: TrustLevel.unverified,
        signerKeyId: null,
        sourceKind: InstallSourceKind.file,
        sourceValue: 'p.golpo',
        installedAt: DateTime.utc(2026),
        enabled: true,
        manifest: (parsed as ManifestParsed).manifest,
        canonicalManifest: '{}',
        manifestSha256: 'a' * 64,
        bundleSha256: 'b' * 64,
        iconSha256: null,
      );
    }

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('golpo-directory-');
      db = LibraryDatabase(NativeDatabase.memory());
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
      final secrets = InMemorySecretRegistry();
      kv = PluginStorageService(db);
      keystore = InMemorySecureKeyValueStore();
      final secure = PluginSecureStorageService(
        store: keystore,
        secrets: secrets,
      );
      table = GatewayPluginTable();
      records = {};
      changes = StreamController<PluginStateChange>.broadcast();
      resolver = _RefusingResolver();
      directory = HostServicesDirectory(
        plugins: table,
        records: (id) async => records[id],
        changes: changes.stream,
        shared: HostServiceRouter()
          ..addAll(kv.hostMembers)
          ..addAll(secure.handlers),
        appVersion: '1.0.0',
        cookies: PluginCookieStore(db, secrets: secrets),
        clientFor: (allowlist) =>
            SecureHttpClient(allowlist: allowlist, resolver: resolver),
        secrets: secrets,
      );
      scheduler = PluginScheduler(
        hostDispatcher: directory,
        beforeLoad: secure.preloadSecrets,
        signInFlavour: SignInFlavour.open,
      );
      for (final (id, host) in [
        (a, 'api.example.org'),
        (b, 'cdn.example.org'),
      ]) {
        final r = records[id] = record(id, [host]);
        table.put(GatewayPlugin.fromManifest(r.manifest));
        final file = File('${tmp.path}/$id.js')..writeAsStringSync(_runner);
        await scheduler.register(
          PluginBundle(
            pluginId: id,
            capabilities: const {PluginCapability.search},
            bundlePath: file.path,
            sha256: hexOf(
              const DartSha256().hashSync(file.readAsBytesSync()).bytes,
            ),
            networkDomains: [host],
            secureStorage: true,
          ),
        );
      }
    });

    tearDown(() async {
      await scheduler.dispose();
      await directory.dispose();
      await changes.close();
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    Future<Map<String, Object?>> run(String id, String body) async =>
        ((await scheduler.call(
          id,
          'search',
          args: ['$_prelude\n$body', null],
        )) as Map).cast<String, Object?>();

    test('storage and secure storage namespaces do not cross', () async {
      await run(a, r'''
        await host.storage.set('k', 'A-KV');
        await host.secureStorage.set('k', 'A-SECURE');
        return {};
      ''');
      final seen = await run(b, r'''
        const kv = await host.storage.get('k');
        const secure = await host.secureStorage.get('k');
        await host.storage.set('k', 'B-KV');
        await host.secureStorage.set('k', 'B-SECURE');
        return { kv, secure, keys: await host.storage.keys() };
      ''');
      expect(seen, {
        'kv': null,
        'secure': null,
        'keys': ['k'],
      });
      final mine = await run(a, r'''
        return {
          kv: await host.storage.get('k'),
          secure: await host.secureStorage.get('k'),
        };
      ''');
      expect(mine, {'kv': 'A-KV', 'secure': 'A-SECURE'});
      expect(await kv.get(a, 'k'), 'A-KV');
      expect(await kv.get(b, 'k'), 'B-KV');
    });

    test(
      'a plugin cannot fetch a domain only another plugin declared',
      () async {
        final result = await run(a, r'''
        return {
          other: await E(host.fetch('https://cdn.example.org/b')),
          own: await E(host.fetch('https://api.example.org/a')),
        };
      ''');
        expect(result['other'], 'network/domain-not-allowed');
        // Its own domain gets as far as the resolver: the client is A's.
        expect(result['own'], 'network/dns-failed');
        expect(resolver.lookups, ['api.example.org']);
        final fromB = await run(b, r'''
        return { other: await E(host.fetch('https://api.example.org/a')) };
      ''');
        expect(fromB['other'], 'network/domain-not-allowed');
        expect(resolver.lookups, ['api.example.org']);
      },
    );

    test(
      "a removed plugin's requests are refused; the other plugin works",
      () async {
        await run(a, r'''
        await host.storage.set('k', 'A-KV');
        return {};
      ''');
        records.remove(a);
        directory.forget(a);
        final refused = await run(a, r'''
        return {
          kv: await E(host.storage.get('k')),
          fetch: await E(host.fetch('https://api.example.org/a')),
        };
      ''');
        expect(refused, {
          'kv': 'plugin-fault/$notInstalledReason',
          'fetch': 'plugin-fault/$notInstalledReason',
        });
        expect(
          await run(b, r'''
          return { kv: await host.storage.get('k') };
        '''),
          {'kv': null},
        );
      },
    );
  });
}
