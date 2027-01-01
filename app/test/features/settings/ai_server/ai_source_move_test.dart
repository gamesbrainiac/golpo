/// The server set up before there were several sources becomes the first one
/// (add-book-summaries design D22). Broken off after any write, nothing is
/// lost, nobody is asked again, and a withdrawn consent stays withdrawn.
@Tags(['security'])
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../../support/ai_server_harness.dart';
import '../../../support/replace_unlink_harness.dart' show MemorySettingsStore;

/// The app is killed after a number of writes: nothing works any more.
final class _Kill {
  _Kill(this.writesLeft);

  /// Null for never.
  int? writesLeft;
  var writes = 0;
  var isDead = false;

  void read() {
    if (isDead) throw const SecureStoreException(SecureStoreFailure.locked);
  }

  void write() {
    read();
    if (writesLeft == writes) {
      isDead = true;
      read();
    }
    writes++;
  }
}

final class _Secure implements SecureKeyValueStore {
  _Secure(this._store, this._kill);

  final SecureKeyValueStore _store;
  final _Kill _kill;

  @override
  Future<String?> read(String key) async {
    _kill.read();
    return _store.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    _kill.write();
    await _store.write(key, value);
  }

  @override
  Future<void> delete(String key) async {
    _kill.write();
    await _store.delete(key);
  }

  @override
  Future<Set<String>?> keysWithPrefix(String prefix) async {
    _kill.read();
    return _store.keysWithPrefix(prefix);
  }
}

final class _Settings extends Fake implements SettingsStore {
  _Settings(this._store, this._kill);

  final SettingsStore _store;
  final _Kill _kill;

  @override
  Future<String?> getString(String key) async {
    _kill.read();
    return _store.getString(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    _kill.write();
    await _store.setString(key, value);
  }

  @override
  Future<void> remove(String key) async {
    _kill.write();
    await _store.remove(key);
  }
}

/// Records the key that a model would be asked with.
final class _Connection implements AiServerConnection {
  const _Connection(this.sent);

  final List<String?> sent;

  @override
  Future<List<String>> models({CancelToken? cancel}) => throw StateError('no');

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) => _Model(name, contextTokens);
}

final class _Model extends Fake implements SummaryModel {
  _Model(this.name, this.contextTokens);

  @override
  final String name;

  @override
  final int contextTokens;
}

void main() {
  late InMemorySecureKeyValueStore secure;
  late MemorySettingsStore settings;
  late List<String?> keys;

  setUp(() async {
    secure = InMemorySecureKeyValueStore();
    settings = MemorySettingsStore();
    keys = [];
  });

  /// What the version before left.
  Future<void> seed({bool withdrawn = false}) async {
    await seedAiServer(secure);
    final before = SecureAiServerStore.before(secure);
    await before.writeContextTokens(16384);
    await before.writeReached(AiServerReached.home);
    settings.values[aiServerRecordSettingKey] = withdrawn
        ? 'withdrawn'
        : 'kept';
    settings.values[summariesAheadSettingKey] = 'true';
  }

  /// Starts the app, which is killed after [writes]; gives how many it made.
  Future<(AiServerSetup?, int, SummaryModel?)> start([int? writes]) async {
    final kill = _Kill(writes);
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        aiServerSecureStoreProvider.overrideWithValue(_Secure(secure, kill)),
        aiServerRecordProvider.overrideWith(
          (ref) => AiServerRecord(_Settings(settings, kill)),
        ),
        aiServerConnectorProvider.overrideWithValue((address, token) {
          keys.add(token?.headerFor(address));
          return _Connection(keys);
        }),
        localNetworkAccessProvider.overrideWithValue(FakeLocalNetwork()),
        aiServerResolverProvider.overrideWithValue(FakeNames({})),
      ],
    );
    try {
      final setup = await container.read(aiServerProvider.future);
      return (setup, kill.writes, setup.model);
    } on Exception catch (_) {
      return (null, kill.writes, null);
    } finally {
      container.dispose();
    }
  }

  Future<void> expectMoved({bool withdrawn = false}) async {
    keys.clear();
    final (setup, _, model) = await start();
    final source = setup!.sources.single;
    expect(setup.inUse, same(source));
    expect(source.id, firstAiSourceId);
    expect(source.name, '192.168.1.20');
    expect('${source.address!.base}', homeAddress);
    expect((source.hasToken, source.modelName), (true, 'gemma4:12b'));
    expect((source.contextTokens, source.isPreparing), (16384, true));
    expect(
      (source.hasConsent, source.isWithdrawalUnfinished),
      (!withdrawn, withdrawn),
    );
    expect(model == null, withdrawn);
    expect(keys, withdrawn ? isEmpty : ['Bearer $secretToken']);
    final store = SecureAiServerStore(secure, firstAiSourceId);
    expect(await store.readToken(), contains(secretToken));
    expect(await store.readReached(), AiServerReached.home);
    // Nothing is left of before, and nothing is there twice.
    expect(
      secure.items.keys,
      everyElement(startsWith('golpo.ai-server.$firstAiSourceId.')),
    );
    expect(secure.items, hasLength(7));
    expect(settings.values.keys, {
      aiServerRecordSettingKey,
      aiSourcesSettingKey,
    });
    expect(settings.values[aiServerRecordSettingKey], 'kept');
    expect(await AiServerRecord(settings).watchPreparing().first, isTrue);
  }

  for (final withdrawn in [false, true]) {
    final which = withdrawn ? 'with a withdrawn consent' : 'complete';

    test('$which: everything moves', () async {
      await seed(withdrawn: withdrawn);
      await expectMoved(withdrawn: withdrawn);
      // It is not done twice.
      expect((await start()).$2, 0);
    });

    test('$which: broken off after every write', () async {
      await seed(withdrawn: withdrawn);
      final all = (await start()).$2;
      expect(all, greaterThan(15));
      for (var writes = 0; writes <= all; writes++) {
        secure = InMemorySecureKeyValueStore();
        settings = MemorySettingsStore();
        await seed(withdrawn: withdrawn);
        keys.clear();
        final (_, made, model) = await start(writes);
        expect(made, writes);
        // Nothing may be used by halves, or after a withdrawal.
        if (writes < all || withdrawn) expect(model, isNull);
        if (withdrawn) expect(keys, isEmpty);
        // The key is in one of the two places, whole.
        expect(
          secure.items.values.where((value) => value.contains(secretToken)),
          isNotEmpty,
          reason: 'after $writes writes',
        );
        await expectMoved(withdrawn: withdrawn);
      }
    });

    test('$which: broken off twice', () async {
      await seed(withdrawn: withdrawn);
      final all = (await start()).$2;
      for (var first = 0; first < all; first++) {
        for (var second = 0; second < all; second += 2) {
          secure = InMemorySecureKeyValueStore();
          settings = MemorySettingsStore();
          await seed(withdrawn: withdrawn);
          await start(first);
          await start(second);
          await expectMoved(withdrawn: withdrawn);
        }
      }
    });
  }

  test('a copy that is not what was written stops it', () async {
    await seed();
    final bad = _Forgetful(secure);
    final record = AiServerRecord(settings);
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        aiServerSecureStoreProvider.overrideWithValue(bad),
        aiServerRecordProvider.overrideWith((ref) => record),
      ],
    );
    addTearDown(container.dispose);
    await expectLater(
      container.read(aiServerProvider.future),
      throwsA(isA<SecureStoreException>()),
    );
    expect(await record.read(), isNull);
    await expectMoved();
  });

  test('without a server nothing becomes a source', () async {
    settings.values[aiServerRecordSettingKey] = 'kept';
    // What a removal that failed may have left.
    secure.seed('golpo.ai-server.model', 'gemma4:12b');
    final (setup, _, _) = await start();
    expect(setup!.sources, isEmpty);
    expect(setup.inUse, isNull);
    expect(secure.items, isEmpty);
  });

  test('old items that cannot be deleted count for nothing, and go with the '
      'key', () async {
    await seed();
    keepOldToken(secure);
    final (setup, _, model) = await start();
    expect(setup!.hasToken, isTrue);
    expect(model, isNotNull);
    expect(secure.items, contains('golpo.ai-server.token'));
    await expectMoved();
  });

  test('the switch is read before the move too', () async {
    await seed();
    final changes = <bool>[];
    final sub = AiServerRecord(settings).watchPreparing().listen(changes.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    expect(changes, [true]);
    await start();
    await pumpEventQueue();
    expect(changes, [true]);
  });
}

/// Says that a token was written, and does not keep it.
final class _Forgetful implements SecureKeyValueStore {
  const _Forgetful(this._store);

  final SecureKeyValueStore _store;

  @override
  Future<String?> read(String key) => _store.read(key);

  @override
  Future<void> write(String key, String value) async {
    if (!key.endsWith('token')) await _store.write(key, value);
  }

  @override
  Future<void> delete(String key) => _store.delete(key);

  @override
  Future<Set<String>?> keysWithPrefix(String prefix) =>
      _store.keysWithPrefix(prefix);
}
