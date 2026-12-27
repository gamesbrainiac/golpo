// host.secureStorage (task 3.7 of add-plugin-runtime, PLG-307): the
// service over an in-memory keystore that models keystore quirks, the
// router, the scheduler's preload seam, and the grant through the real
// QuickJS runtime.
//
// Determinism: concurrency tests gate the fake store's operations on
// completers; nothing waits on a fixed delay.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _token = 'tok-SECRET-value-0123456789';

/// Records every value handed to the registry (and still registers it).
final class RecordingSecretRegistry implements SecretRegistry {
  final inner = InMemorySecretRegistry();
  final added = <(String, String)>[];
  final removed = <(String, String)>[];
  final cleared = <String>[];

  @override
  void add(String pluginId, String value) {
    added.add((pluginId, value));
    inner.add(pluginId, value);
  }

  @override
  void addBytes(String pluginId, List<int> bytes) =>
      inner.addBytes(pluginId, bytes);

  @override
  void clearPlugin(String pluginId) {
    cleared.add(pluginId);
    inner.clearPlugin(pluginId);
  }

  @override
  SecretMatcher matcherFor(String pluginId) => inner.matcherFor(pluginId);

  @override
  void remove(String pluginId, String value) {
    removed.add((pluginId, value));
    inner.remove(pluginId, value);
  }

  @override
  void removeBytes(String pluginId, List<int> bytes) =>
      inner.removeBytes(pluginId, bytes);

  List<String> valuesOf(String pluginId) => [
    for (final (id, v) in added)
      if (id == pluginId) v,
  ];
}

late InMemorySecureKeyValueStore store;
late RecordingSecretRegistry secrets;
late PluginSecureStorageService service;

const _a = 'org.example.a';
const _b = 'org.example.b';

TypeMatcher<HostCallError> _refused(String code, String reason) =>
    isA<HostCallError>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.reason, 'reason', reason);

final _invalid = _refused('plugin-fault', 'invalid-argument');
final _quota = _refused('plugin-fault', 'storage-quota');
final _unavailable = _refused('plugin-fault', 'secure-storage-unavailable');

Future<Object?> _settle(Future<Object?> f) =>
    f.then<Object?>((v) => v, onError: (Object e) => e);

HostRequest _request(String pluginId, String member, List<Object?> args) =>
    HostRequest(
      pluginId: pluginId,
      callId: 1,
      entryPoint: 'search',
      requestId: 1,
      member: member,
      args: List.unmodifiable(args),
      cancellation: HostCallCancellation(),
    );

Map<String, Object?> _index(String pluginId) =>
    jsonDecode(store.items[securePluginIndexKey(pluginId)]!)
        as Map<String, Object?>;

Future<void> _fill(String pluginId, int n) async {
  for (var i = 0; i < n; i++) {
    await service.set(pluginId, 'k$i', 'value-$i');
  }
}

void main() {
  setUp(() {
    store = InMemorySecureKeyValueStore();
    secrets = RecordingSecretRegistry();
    service = PluginSecureStorageService(store: store, secrets: secrets);
  });

  group('round trip', () {
    test('set then get returns the value', () async {
      await service.set(_a, 'refresh', _token);
      expect(await service.get(_a, 'refresh'), _token);
    });

    test('a missing key reads as null', () async {
      expect(await service.get(_a, 'nothing'), isNull);
    });

    test('set overwrites', () async {
      await service.set(_a, 'refresh', 'first-value-1234');
      await service.set(_a, 'refresh', 'second-value-5678');
      expect(await service.get(_a, 'refresh'), 'second-value-5678');
      expect(_index(_a)['keys'], ['refresh']);
    });

    test('remove deletes; removing a missing key succeeds', () async {
      await service.set(_a, 'refresh', _token);
      await service.remove(_a, 'refresh');
      expect(await service.get(_a, 'refresh'), isNull);
      expect(store.items.keys, isNot(contains('golpo.plugin.$_a.refresh')));
      await service.remove(_a, 'refresh');
      expect(_index(_a)['keys'], isEmpty);
    });

    test('empty and non-ASCII strings survive', () async {
      await service.set(_a, 'empty', '');
      await service.set(_a, 'text', 'naïve €𝄞 字');
      expect(await service.get(_a, 'empty'), '');
      expect(await service.get(_a, 'text'), 'naïve €𝄞 字');
    });

    test('Token stored in the keychain: the value is in the secure store '
        'under the plugin namespace, and the index holds names only', () async {
      await service.set(_a, 'refresh', _token);
      expect(store.items['golpo.plugin.$_a.refresh'], _token);
      expect(store.items[securePluginIndexKey(_a)], isNot(contains(_token)));
      expect(_index(_a), {
        'v': 1,
        'keys': ['refresh'],
      });
    });
  });

  group('isolation', () {
    test('Another plugin cannot read the token', () async {
      await service.set(_a, 'refresh', _token);
      expect(await service.get(_b, 'refresh'), isNull);
      await service.remove(_b, 'refresh');
      expect(await service.get(_a, 'refresh'), _token);
    });

    test('dotted ids: plugin a.b key c.d is refused, so it cannot reach '
        'plugin a.b.c key d', () async {
      await service.set('a.b.c', 'd', _token);
      await expectLater(service.get('a.b', 'c.d'), throwsA(_invalid));
      await expectLater(service.set('a.b', 'c.d', 'x'), throwsA(_invalid));
      await expectLater(service.remove('a.b', 'c.d'), throwsA(_invalid));
      expect(await service.get('a.b.c', 'd'), _token);
    });

    test('plugins a.b (key c) and a.b.c (key d) keep separate items', () async {
      await service.set('a.b', 'c', 'value-of-ab-c');
      await service.set('a.b.c', 'd', 'value-of-abc-d');
      expect(
        store.items.keys,
        containsAll(['golpo.plugin.a.b.c', 'golpo.plugin.a.b.c.d']),
      );
      expect(await service.get('a.b', 'c'), 'value-of-ab-c');
      expect(await service.get('a.b.c', 'd'), 'value-of-abc-d');
      expect(await service.get('a.b', 'd'), isNull);
      expect(await service.get('a.b.c', 'c'), isNull);
    });

    test('a fresh service (lost in-memory index) reconciles only its own '
        'names from the prefix listing', () async {
      await service.set('a.b', 'c', 'value-of-ab-c');
      await service.set('a.b.c', 'd', 'value-of-abc-d');
      store.seed(securePluginIndexKey('a.b'), 'not json');
      final fresh = PluginSecureStorageService(store: store, secrets: secrets);
      await fresh.set('a.b', 'e', 'value-of-ab-e');
      expect(_index('a.b')['keys'], ['c', 'e']);
    });

    test('deleteForPlugin(a.b) leaves plugin a.b.c alone', () async {
      await service.set('a.b', 'c', 'value-of-ab-c');
      await service.set('a.b.c', 'd', 'value-of-abc-d');
      await service.deleteForPlugin('a.b');
      expect(await service.get('a.b', 'c'), isNull);
      expect(await service.get('a.b.c', 'd'), 'value-of-abc-d');
      expect(store.items.keys, isNot(contains(securePluginIndexKey('a.b'))));
    });

    test("another plugin's namespaced name, paths and odd keys are refused "
        'as keys', () async {
      await service.set(_a, 'refresh', _token);
      for (final key in <Object?>[
        'golpo.plugin.$_a.refresh',
        '$_a.refresh',
        '../refresh',
        'a/b',
        'a b',
        'clé',
        '',
        'k' * 65,
        'refresh\u0000',
        42,
        null,
        ['refresh'],
      ]) {
        await expectLater(
          service.get(_b, key),
          throwsA(_invalid),
          reason: '$key',
        );
        await expectLater(service.set(_b, key, 'v'), throwsA(_invalid));
        await expectLater(service.remove(_b, key), throwsA(_invalid));
      }
      expect(await service.get(_b, 'k' * 64), isNull);
      expect(await service.get(_a, 'refresh'), _token);
    });

    test('the plugin id comes only from the request', () async {
      await service.set(_a, 'refresh', _token);
      final r = await service.dispatch(
        _request(_b, 'secureStorage.get', ['refresh']),
      );
      expect(r, isNull);
      await expectLater(
        service.dispatch(_request(_b, 'secureStorage.get', [_a, 'refresh'])),
        throwsA(_invalid),
      );
    });
  });

  group('values', () {
    test('only strings are stored', () async {
      for (final v in <Object?>[
        null,
        1,
        true,
        <Object?>[],
        <String, Object?>{},
      ]) {
        await expectLater(service.set(_a, 'k', v), throwsA(_invalid));
      }
      expect(store.items, isEmpty);
    });

    test('a lone surrogate is refused (it would not round-trip)', () async {
      await expectLater(service.set(_a, 'k', 'ab\uD800c'), throwsA(_invalid));
      await expectLater(service.set(_a, 'k', '\uDC00'), throwsA(_invalid));
    });

    test(
      '8 KB is measured in UTF-8 bytes: exactly 8192 passes, 8193 fails',
      () async {
        await service.set(_a, 'ascii', 'a' * 8192);
        await expectLater(
          service.set(_a, 'ascii1', 'a' * 8193),
          throwsA(_quota),
        );
        // € is 3 bytes: 2730 of them are 8190 bytes, 2731 are 8193.
        await service.set(_a, 'euro', '€' * 2730 + 'ab');
        await expectLater(
          service.set(_a, 'euro1', '€' * 2731),
          throwsA(_quota),
        );
        // 𝄞 is 4 bytes (a surrogate pair): 2048 of them are 8192 bytes.
        await service.set(_a, 'clef', '𝄞' * 2048);
        await expectLater(
          service.set(_a, 'clef1', '𝄞' * 2048 + 'a'),
          throwsA(_quota),
        );
        expect(_index(_a)['keys'], ['ascii', 'clef', 'euro']);
        expect(await service.get(_a, 'clef'), '𝄞' * 2048);
      },
    );

    test('an oversized overwrite leaves the old value', () async {
      await service.set(_a, 'k', 'old-value-1234');
      await expectLater(service.set(_a, 'k', 'a' * 8193), throwsA(_quota));
      expect(await service.get(_a, 'k'), 'old-value-1234');
    });
  });

  group('quota', () {
    test('32 entries fit; the 33rd is refused and nothing changes', () async {
      await _fill(_a, 32);
      final before = Map.of(store.items);
      await expectLater(service.set(_a, 'extra', 'value'), throwsA(_quota));
      expect(store.items, before);
      expect(await service.get(_a, 'extra'), isNull);
    });

    test('at 32, overwriting an existing key still works', () async {
      await _fill(_a, 32);
      await service.set(_a, 'k5', 'new-value-5');
      expect(await service.get(_a, 'k5'), 'new-value-5');
    });

    test('removing one makes room for one', () async {
      await _fill(_a, 32);
      await service.remove(_a, 'k0');
      await service.set(_a, 'extra', 'value');
      await expectLater(service.set(_a, 'extra2', 'value'), throwsA(_quota));
    });

    test('the quota is per plugin', () async {
      await _fill(_a, 32);
      await service.set(_b, 'k', 'value');
    });

    test(
      'two concurrent sets of new keys at 31 entries: exactly one wins',
      () async {
        await _fill(_a, 31);
        final gate = Completer<void>();
        store.delay = () => gate.future;
        final one = _settle(service.set(_a, 'x', 'value-x'));
        final two = _settle(service.set(_a, 'y', 'value-y'));
        gate.complete();
        final results = await Future.wait([one, two]);
        store.delay = null;
        expect(results.where((r) => r == null), hasLength(1));
        expect(
          results.whereType<HostCallError>().single.reason,
          'storage-quota',
        );
        expect((_index(_a)['keys']! as List).length, 32);
        final stored = store.items.keys.where(
          (k) => k.startsWith('golpo.plugin.$_a.'),
        );
        expect(stored, hasLength(32));
      },
    );

    test('concurrent operations of different plugins do not wait on each '
        'other', () async {
      final gate = Completer<void>();
      store.delay = () async {
        if (store.journal.last.contains(_a)) await gate.future;
      };
      final slow = service.set(_a, 'k', 'value-a');
      await service.set(_b, 'k', 'value-b');
      gate.complete();
      await slow;
      store.delay = null;
      expect(await service.get(_a, 'k'), 'value-a');
    });

    test(
      'a lost index is rebuilt from the listing, so the quota holds',
      () async {
        for (var i = 0; i < 32; i++) {
          store.seed('golpo.plugin.$_a.k$i', 'value-$i');
        }
        await expectLater(service.set(_a, 'extra', 'v'), throwsA(_quota));
        expect((_index(_a)['keys']! as List).length, 32);
      },
    );

    test('a failed index write changes nothing', () async {
      await _fill(_a, 31);
      store.failNext(
        SecureStoreOperation.write,
        SecureStoreFailure.unavailable,
      );
      await expectLater(service.set(_a, 'x', 'v'), throwsA(_unavailable));
      expect((_index(_a)['keys']! as List).length, 31);
      expect(store.items.keys, isNot(contains('golpo.plugin.$_a.x')));
      await service.set(_a, 'y', 'v');
      expect((_index(_a)['keys']! as List).length, 32);
    });

    test('a failed value write after the index write is rolled back', () async {
      await _fill(_a, 31);
      var writes = 0;
      store.delay = () async {
        if (store.journal.last.startsWith('write ')) {
          writes++;
          if (writes == 2) {
            store.failNext(
              SecureStoreOperation.write,
              SecureStoreFailure.unavailable,
            );
          }
        }
      };
      await expectLater(service.set(_a, 'x', 'v'), throwsA(_unavailable));
      store.delay = null;
      expect(_index(_a)['keys'], isNot(contains('x')));
      expect(store.items.keys, isNot(contains('golpo.plugin.$_a.x')));
      await service.set(_a, 'y', 'v');
    });
  });

  group('index without listing', () {
    setUp(() {
      store = InMemorySecureKeyValueStore(canList: false);
      service = PluginSecureStorageService(store: store, secrets: secrets);
    });

    test('the stored index carries the count across services', () async {
      await _fill(_a, 32);
      final fresh = PluginSecureStorageService(store: store, secrets: secrets);
      await expectLater(fresh.set(_a, 'extra', 'v'), throwsA(_quota));
    });

    test('preload drops names whose value is gone (crash between index and '
        'value write)', () async {
      store.seed(
        securePluginIndexKey(_a),
        jsonEncode({
          'v': 1,
          'keys': ['ghost', 'real'],
        }),
      );
      store.seed('golpo.plugin.$_a.real', 'real-value-123');
      await service.preloadSecrets(_a);
      expect(_index(_a)['keys'], ['real']);
      expect(secrets.valuesOf(_a), ['real-value-123']);
    });

    test('deleteForPlugin removes the indexed items and the index', () async {
      await _fill(_a, 3);
      await service.deleteForPlugin(_a);
      expect(store.items, isEmpty);
    });
  });

  group('keystore failures', () {
    test('locked: rate-limited with a retry hint, nothing changed', () async {
      await service.set(_a, 'k', 'value-1234');
      store.failure = SecureStoreFailure.locked;
      for (final f in [
        service.get(_a, 'k'),
        service.set(_a, 'k', 'other'),
        service.remove(_a, 'k'),
      ]) {
        await expectLater(
          f,
          throwsA(
            _refused(
              'rate-limited',
              'secure-storage-locked',
            ).having((e) => e.retryAfterSeconds, 'retry', 60),
          ),
        );
      }
      store.failure = null;
      expect(await service.get(_a, 'k'), 'value-1234');
    });

    test('unavailable: plugin-fault secure-storage-unavailable', () async {
      store.failure = SecureStoreFailure.unavailable;
      await expectLater(service.get(_a, 'k'), throwsA(_unavailable));
      await expectLater(service.set(_a, 'k', 'v'), throwsA(_unavailable));
      await expectLater(service.remove(_a, 'k'), throwsA(_unavailable));
    });

    test('a failure while loading the index is not cached', () async {
      store.failNext(SecureStoreOperation.read, SecureStoreFailure.locked);
      await expectLater(
        service.set(_a, 'k', 'v'),
        throwsA(_refused('rate-limited', 'secure-storage-locked')),
      );
      await service.set(_a, 'k', 'value-1234');
      expect(await service.get(_a, 'k'), 'value-1234');
    });

    test('an undecryptable item reads as null, is deleted, and can be set '
        'again', () async {
      await service.set(_a, 'k', 'value-1234');
      store.corrupt('golpo.plugin.$_a.k');
      expect(await service.get(_a, 'k'), isNull);
      expect(store.items.keys, isNot(contains('golpo.plugin.$_a.k')));
      expect(_index(_a)['keys'], isEmpty);
      await service.set(_a, 'k', 'value-5678');
      expect(await service.get(_a, 'k'), 'value-5678');
    });

    test('an undecryptable item can be overwritten and removed', () async {
      await service.set(_a, 'k', 'value-1234');
      await service.set(_a, 'j', 'value-1234');
      store
        ..corrupt('golpo.plugin.$_a.k')
        ..corrupt('golpo.plugin.$_a.j');
      await service.set(_a, 'k', 'value-new');
      expect(await service.get(_a, 'k'), 'value-new');
      await service.remove(_a, 'j');
      expect(store.items.keys, isNot(contains('golpo.plugin.$_a.j')));
    });

    test('a listing that fails on a corrupt item falls back to the stored '
        'index', () async {
      await _fill(_a, 32);
      store.corrupt('golpo.plugin.$_a.k3');
      final fresh = PluginSecureStorageService(store: store, secrets: secrets);
      await expectLater(fresh.set(_a, 'extra', 'v'), throwsA(_quota));
    });

    test('a corrupt index item is rebuilt from the listing', () async {
      await _fill(_a, 2);
      store.corrupt(securePluginIndexKey(_a));
      final fresh = PluginSecureStorageService(store: store, secrets: secrets);
      store.listingFailsOnCorrupt = false;
      await fresh.set(_a, 'k9', 'v');
      expect(_index(_a)['keys'], ['k0', 'k1', 'k9']);
    });

    test(
      'an unexpected exception from the store maps to unavailable',
      () async {
        final broken = PluginSecureStorageService(
          store: _ThrowingStore(),
          secrets: secrets,
        );
        await expectLater(broken.get(_a, 'k'), throwsA(_unavailable));
        await expectLater(broken.set(_a, 'k', 'v'), throwsA(_unavailable));
      },
    );
  });

  group('nothing sensitive leaks', () {
    test('no error, exception or toString carries a value or key', () async {
      final texts = <String>[];
      Future<void> capture(Future<Object?> f) async {
        final r = await _settle(f);
        if (r is HostCallError) texts.addAll([r.message, '$r']);
      }

      await service.set(_a, 'refresh', _token);
      await capture(service.set(_a, 'refresh', '$_token${'x' * 9000}'));
      await capture(service.set(_a, 'golpo.plugin.$_token', _token));
      store.failure = SecureStoreFailure.locked;
      await capture(service.get(_a, 'refresh'));
      await capture(service.set(_a, 'refresh', _token));
      store.failure = SecureStoreFailure.unavailable;
      await capture(service.get(_a, 'refresh'));
      store.failure = null;
      await _fill(_a, 31);
      await capture(service.set(_a, 'refresh2', _token));
      texts
        ..add('$service')
        ..add('$store')
        ..add('${const SecureStoreException(SecureStoreFailure.corrupt)}');
      expect(texts, hasLength(greaterThan(10)));
      for (final t in texts) {
        expect(t, isNot(contains(_token)));
        expect(t, isNot(contains('refresh')));
        expect(t, isNot(contains('value-')));
      }
    });

    test('deleteForPlugin failures name no key', () async {
      await service.set(_a, 'refresh', _token);
      store.failure = SecureStoreFailure.unavailable;
      final e = await _settle(service.deleteForPlugin(_a));
      expect(e, isA<SecureStoreException>());
      expect('$e', isNot(contains('refresh')));
      expect('$e', isNot(contains(_token)));
    });

    test('the store journal records keys, never values', () async {
      await service.set(_a, 'refresh', _token);
      await service.get(_a, 'refresh');
      expect(store.journal.join('\n'), isNot(contains(_token)));
    });
  });

  group('secret registry', () {
    test(
      'every value written and read is registered before it returns',
      () async {
        await service.set(_a, 'refresh', _token);
        expect(secrets.valuesOf(_a), [_token]);
        store.seed('golpo.plugin.$_a.other', 'seeded-secret-987');
        expect(await service.get(_a, 'other'), 'seeded-secret-987');
        expect(secrets.valuesOf(_a), [_token, 'seeded-secret-987']);
        expect(secrets.valuesOf(_b), isEmpty);
        expect(secrets.matcherFor(_a).isEmpty, isFalse);
        expect(secrets.matcherFor(_b).isEmpty, isTrue);
      },
    );

    test('a value is registered even when its write then fails', () async {
      store.failure = SecureStoreFailure.unavailable;
      await _settle(service.set(_a, 'refresh', _token));
      expect(secrets.valuesOf(_a), [_token]);
    });

    test('refused values (not text, too large) are not registered', () async {
      await _settle(service.set(_a, 'k', 'a' * 8193));
      await _settle(service.set(_a, 'k', 42));
      expect(secrets.added, isEmpty);
    });

    test('overwrite and remove never unregister', () async {
      await service.set(_a, 'refresh', _token);
      await service.set(_a, 'refresh', 'second-secret-456');
      await service.remove(_a, 'refresh');
      expect(secrets.removed, isEmpty);
      expect(secrets.cleared, isEmpty);
    });

    test('preloadSecrets registers everything the plugin already has, and '
        'only that plugin', () async {
      await service.set(_a, 'one', 'stored-secret-111');
      await service.set(_a, 'two', 'stored-secret-222');
      await service.set(_b, 'one', 'other-secret-333');
      final later = RecordingSecretRegistry();
      final restarted = PluginSecureStorageService(
        store: store,
        secrets: later,
      );
      await restarted.preloadSecrets(_a);
      expect(
        later.valuesOf(_a),
        unorderedEquals(['stored-secret-111', 'stored-secret-222']),
      );
      expect(later.valuesOf(_b), isEmpty);
    });

    test('preloadSecrets never throws', () async {
      await service.set(_a, 'one', 'stored-secret-111');
      final later = RecordingSecretRegistry();
      final restarted = PluginSecureStorageService(
        store: store,
        secrets: later,
      );
      store.failure = SecureStoreFailure.locked;
      await restarted.preloadSecrets(_a);
      store.failure = SecureStoreFailure.unavailable;
      await restarted.preloadSecrets(_a);
      store.failure = null;
      store.corrupt('golpo.plugin.$_a.one');
      await restarted.preloadSecrets(_a);
      await restarted.preloadSecrets('Not An Id');
      expect(later.added, isEmpty);
    });

    test('deleteForPlugin wipes the plugin and clears its registrations; '
        'clear (sign-out) wipes and keeps them', () async {
      await service.set(_a, 'one', 'stored-secret-111');
      await service.set(_b, 'one', 'stored-secret-222');
      await service.clear(_b);
      expect(await service.get(_b, 'one'), isNull);
      expect(secrets.cleared, isEmpty);
      expect(secrets.matcherFor(_b).isEmpty, isFalse);
      await service.deleteForPlugin(_a);
      expect(await service.get(_a, 'one'), isNull);
      expect(secrets.cleared, [_a]);
      expect(secrets.matcherFor(_a).isEmpty, isTrue);
      expect(store.items, isEmpty);
    });

    test('deleteForPlugin keeps the registrations when a delete fails, and '
        'a retry finishes', () async {
      await _fill(_a, 3);
      store.failNext(
        SecureStoreOperation.delete,
        SecureStoreFailure.unavailable,
      );
      await expectLater(
        service.deleteForPlugin(_a),
        throwsA(isA<SecureStoreException>()),
      );
      expect(secrets.cleared, isEmpty);
      await service.deleteForPlugin(_a);
      expect(store.items, isEmpty);
      expect(secrets.cleared, [_a]);
    });

    test(
      'after deleteForPlugin a reinstall starts empty and counts from 0',
      () async {
        await _fill(_a, 32);
        await service.deleteForPlugin(_a);
        await _fill(_a, 32);
        expect(await service.get(_a, 'k31'), 'value-31');
      },
    );
  });

  group('dispatch', () {
    test('get, set and remove with exactly their arguments', () async {
      expect(
        await service.dispatch(
          _request(_a, 'secureStorage.set', ['k', 'value-1234']),
        ),
        isNull,
      );
      expect(
        await service.dispatch(_request(_a, 'secureStorage.get', ['k'])),
        'value-1234',
      );
      expect(
        await service.dispatch(_request(_a, 'secureStorage.remove', ['k'])),
        isNull,
      );
      expect(
        await service.dispatch(_request(_a, 'secureStorage.get', ['k'])),
        isNull,
      );
    });

    test('wrong argument counts are refused', () async {
      for (final (member, args) in <(String, List<Object?>)>[
        ('secureStorage.get', []),
        ('secureStorage.get', ['k', 'x']),
        ('secureStorage.set', ['k']),
        ('secureStorage.set', ['k', 'v', 'x']),
        ('secureStorage.remove', []),
        ('secureStorage.remove', ['k', 'x']),
      ]) {
        await expectLater(
          service.dispatch(_request(_a, member, args)),
          throwsA(_invalid),
          reason: '$member $args',
        );
      }
      expect(store.items, isEmpty);
    });

    test('other members and malformed plugin ids are host errors', () async {
      await expectLater(
        service.dispatch(_request(_a, 'secureStorage.keys', [])),
        throwsA(_refused('plugin-fault', 'host-error')),
      );
      await expectLater(
        service.dispatch(_request(_a, 'storage.get', ['k'])),
        throwsA(_refused('plugin-fault', 'host-error')),
      );
      for (final id in ['', 'nodot', 'a.b.', 'A.b', 'a..b']) {
        await expectLater(
          service.dispatch(_request(id, 'secureStorage.get', ['k'])),
          throwsA(_refused('plugin-fault', 'host-error')),
        );
      }
      expect(() => service.deleteForPlugin('a..b'), throwsArgumentError);
    });
  });

  group('HostServiceRouter', () {
    test(
      'the service registers exactly the three secureStorage members',
      () async {
        expect(service.handlers.keys, {
          'secureStorage.get',
          'secureStorage.set',
          'secureStorage.remove',
        });
        final router = HostServiceRouter()..addAll(service.handlers);
        await router.dispatch(
          _request(_a, 'secureStorage.set', ['k', 'value']),
        );
        expect(
          await router.dispatch(_request(_a, 'secureStorage.get', ['k'])),
          'value',
        );
        await expectLater(
          router.dispatch(_request(_a, 'secureStorage.keys', [])),
          throwsA(_refused('plugin-fault', 'unknown-member')),
        );
        expect(() => router.addAll(service.handlers), throwsStateError);
      },
    );
  });

  group('through the real runtime (QuickJS)', () {
    late Directory dir;
    var n = 0;
    setUp(() => dir = Directory.systemTemp.createTempSync('golpo-secure-'));
    tearDown(() => dir.deleteSync(recursive: true));

    PluginBundle bundle(String id, {required bool secureStorage}) {
      final file = File('${dir.path}/b${n++}.js')..writeAsStringSync(_runner);
      return PluginBundle(
        pluginId: id,
        capabilities: const {PluginCapability.search},
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
        apiVersion: const ApiVersion(1, 0),
        secureStorage: secureStorage,
      );
    }

    Future<Object?> run(
      String id,
      String body, {
      required bool secureStorage,
    }) async {
      final rt = PluginRuntime(
        bundle(id, secureStorage: secureStorage),
        hostDispatcher: (HostServiceRouter()..addAll(service.handlers)),
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(rt.dispose);
      await rt.load();
      return rt.call('search', [body]);
    }

    test('Secure storage absent without permission', () async {
      final r = await run(_a, r'''
        return { type: typeof host.secureStorage, has: 'secureStorage' in host,
                 keys: Object.getOwnPropertyNames(host).includes('secureStorage') };
      ''', secureStorage: false);
      expect(r, {'type': 'undefined', 'has': false, 'keys': false});
    });

    test('with the permission: set, get, remove and the error shape', () async {
      final r = await run(_a, r'''
        const out = { type: typeof host.secureStorage };
        await host.secureStorage.set('refresh', 'tok-from-js-123456');
        out.got = await host.secureStorage.get('refresh');
        await host.secureStorage.remove('refresh');
        out.after = await host.secureStorage.get('refresh');
        const errOf = async (p) => {
          try { await p; return 'resolved'; }
          catch (e) { return { code: e.code, reason: e.reason }; }
        };
        out.badKey = await errOf(host.secureStorage.get('golpo.plugin.x.y'));
        out.badValue = await errOf(host.secureStorage.set('k', { a: 1 }));
        out.extra = await errOf(host.secureStorage.set('k', 'v', 'extra'));
        out.big = await errOf(host.secureStorage.set('k', 'x'.repeat(8193)));
        return out;
      ''', secureStorage: true);
      expect(r, {
        'type': 'object',
        'got': 'tok-from-js-123456',
        'after': null,
        'badKey': {'code': 'plugin-fault', 'reason': 'invalid-argument'},
        'badValue': {'code': 'plugin-fault', 'reason': 'invalid-argument'},
        'extra': {'code': 'plugin-fault', 'reason': 'invalid-argument'},
        'big': {'code': 'plugin-fault', 'reason': 'storage-quota'},
      });
      expect(secrets.valuesOf(_a), contains('tok-from-js-123456'));
    });

    test('a plugin reads only its own namespace', () async {
      await service.set(_a, 'refresh', _token);
      final r = await run(_b, r'''
        return await host.secureStorage.get('refresh');
      ''', secureStorage: true);
      expect(r, isNull);
    });
  });

  group('PluginScheduler.beforeLoad', () {
    test('preload runs before any plugin code is evaluated', () async {
      final dir = Directory.systemTemp.createTempSync('golpo-preload-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/p.js')
        ..writeAsStringSync('''
host.log.info('top-level code ran');
$_runner''');
      final order = <String>[];
      await service.set(_a, 'refresh', _token);
      final later = RecordingSecretRegistry();
      final restarted = PluginSecureStorageService(
        store: store,
        secrets: later,
      );
      final scheduler = PluginScheduler(
        hostDispatcher: (HostServiceRouter()..addAll(restarted.handlers)),
        logSink: _OrderSink(order),
        beforeLoad: (id) async {
          await restarted.preloadSecrets(id);
          order.add('preloaded ${later.valuesOf(id).length}');
        },
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(scheduler.dispose);
      await scheduler.register(
        PluginBundle(
          pluginId: _a,
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          apiVersion: const ApiVersion(1, 0),
          secureStorage: true,
        ),
      );
      expect(await scheduler.call(_a, 'search', args: ['return 1;']), 1);
      expect(order, ['preloaded 1', 'top-level code ran']);
      expect(later.valuesOf(_a), [_token]);
    });
  });
}

/// `search(src)` runs [src] as the body of an async function.
const _runner = r'''
async function search(src) {
  return await (0, eval)('(async function () {' + src + '\n})')();
}
async function getDetails(id) { return id; }
''';

final class _OrderSink implements PluginLogSink {
  _OrderSink(this.order);

  final List<String> order;

  @override
  void add(PluginLogEntry entry) => order.add(entry.message);
}

final class _ThrowingStore implements SecureKeyValueStore {
  @override
  Future<void> delete(String key) => throw StateError('boom');

  @override
  Future<Set<String>?> keysWithPrefix(String prefix) =>
      throw StateError('boom');

  @override
  Future<String?> read(String key) => throw StateError('boom');

  @override
  Future<void> write(String key, String value) => throw StateError('boom');
}
