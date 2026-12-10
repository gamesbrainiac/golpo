// The flutter_secure_storage adapter of plugin secure storage (PLG-307),
// against a mocked platform channel: the options each platform receives,
// key and value passing, prefix listing and the error classification.
// What the keychain and Keystore really do with these options is only
// observable on a device (docs/platform-config.md).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _secret = 'tok-adapter-secret-42';

final class _Call {
  _Call(this.method, Map<Object?, Object?> args)
    : key = args['key'] as String?,
      value = args['value'] as String?,
      options = (args['options']! as Map<Object?, Object?>)
          .cast<String, String>();

  final String method;
  final String? key;
  final String? value;
  final Map<String, String> options;
}

late List<_Call> _calls;
late Map<String, String> _items;
PlatformException? _nextError;

void _mock() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
        final c = _Call(call.method, call.arguments as Map<Object?, Object?>);
        _calls.add(c);
        final error = _nextError;
        if (error != null) {
          _nextError = null;
          throw error;
        }
        switch (c.method) {
          case 'write':
            _items[c.key!] = c.value!;
            return null;
          case 'read':
            return _items[c.key!];
          case 'delete':
            _items.remove(c.key!);
            return null;
          case 'readAll':
            return _items;
        }
        return null;
      });
}

Future<Object?> _failure(Future<Object?> f) =>
    f.then<Object?>((v) => v, onError: (Object e) => e);

PlatformException _ios(int status) => PlatformException(
  code: 'Unexpected security result code',
  message: 'Code: $status, Message: something about $_secret',
  details: status,
);

PlatformException _android(String exceptionClass) => PlatformException(
  code: 'Exception encountered',
  message: 'Storage operation failed for $_secret',
  details:
      '$exceptionClass: boom\n'
      '\tat com.it_nomads.fluttersecurestorage.FlutterSecureStorage.read',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _calls = [];
    _items = {};
    _nextError = null;
    _mock();
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  group('options', () {
    test('Android: no reset on error, default file names, no biometrics', () {
      final o = golpoSecureStorageAndroidOptions.toMap();
      expect(o['resetOnError'], 'false');
      // The backup rules name the default shared-preferences files, so the
      // namespace and prefix must stay at their defaults.
      expect(o['storageNamespace'], '');
      expect(o['preferencesKeyPrefix'], '');
      expect(o.containsKey('sharedPreferencesName'), isFalse);
      expect(o['enforceBiometrics'], 'false');
      expect(o['migrateWithBackup'], 'false');
    });

    test('iOS: after first unlock, this device only, never synchronised', () {
      final o = golpoSecureStorageIosOptions.toMap();
      expect(o['accessibility'], 'first_unlock_this_device');
      expect(o['synchronizable'], 'false');
      expect(o['accountName'], 'me.nafiulis.golpo.secure-storage');
      expect(o.containsKey('groupId'), isFalse);
    });

    test('Android calls carry the Android options', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await FlutterSecureKeyValueStore().write('golpo.plugin.a.b.k', 'v');
      expect(_calls.single.options, golpoSecureStorageAndroidOptions.toMap());
    });

    test('iOS calls carry the iOS options', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final store = FlutterSecureKeyValueStore();
      await store.write('golpo.plugin.a.b.k', 'v');
      await store.read('golpo.plugin.a.b.k');
      await store.delete('golpo.plugin.a.b.k');
      await store.keysWithPrefix('golpo.plugin.');
      expect(_calls, hasLength(4));
      for (final c in _calls) {
        expect(c.options, golpoSecureStorageIosOptions.toMap());
      }
    });
  });

  group('operations', () {
    test('write, read, delete pass the key and value through', () async {
      final store = FlutterSecureKeyValueStore();
      await store.write('golpo.plugin.a.b.k', _secret);
      expect(_calls.single.method, 'write');
      expect(_calls.single.key, 'golpo.plugin.a.b.k');
      expect(_calls.single.value, _secret);
      expect(await store.read('golpo.plugin.a.b.k'), _secret);
      await store.delete('golpo.plugin.a.b.k');
      expect(await store.read('golpo.plugin.a.b.k'), isNull);
    });

    test('keysWithPrefix lists keys only, filtered by prefix', () async {
      _items.addAll({
        'golpo.plugin.a.b.k': 'v1',
        'golpo.plugin.a.b.c.k': 'v2',
        'golpo.pluginindex.a.b': 'v3',
        'golpo.book.1.key': 'v4',
      });
      expect(
        await FlutterSecureKeyValueStore().keysWithPrefix('golpo.plugin.a.b.'),
        {'golpo.plugin.a.b.k', 'golpo.plugin.a.b.c.k'},
      );
    });
  });

  group('errors', () {
    Future<SecureStoreFailure> failureOf(
      PlatformException error,
      Future<Object?> Function(FlutterSecureKeyValueStore s) op,
    ) async {
      _nextError = error;
      final e = await _failure(op(FlutterSecureKeyValueStore()));
      expect(e, isA<SecureStoreException>());
      expect('$e', isNot(contains(_secret)));
      return (e! as SecureStoreException).failure;
    }

    Future<String?> read(FlutterSecureKeyValueStore s) => s.read('k');
    Future<void> write(FlutterSecureKeyValueStore s) => s.write('k', 'v');
    Future<void> delete(FlutterSecureKeyValueStore s) => s.delete('k');
    Future<Set<String>?> list(FlutterSecureKeyValueStore s) =>
        s.keysWithPrefix('k');

    test('iOS: interaction not allowed is locked', () async {
      for (final op in [read, write, delete, list]) {
        expect(
          await failureOf(_ios(errSecInteractionNotAllowed), op),
          SecureStoreFailure.locked,
        );
      }
    });

    test(
      'iOS: a decode error is corrupt on read, unavailable on write',
      () async {
        expect(
          await failureOf(_ios(errSecDecode), read),
          SecureStoreFailure.corrupt,
        );
        expect(
          await failureOf(_ios(errSecDecode), write),
          SecureStoreFailure.unavailable,
        );
      },
    );

    test('iOS: a missing entitlement is unavailable', () async {
      expect(
        await failureOf(_ios(-34018), read),
        SecureStoreFailure.unavailable,
      );
    });

    test(
      'Android: decryption failures are corrupt on read and listing',
      () async {
        for (final cls in const [
          'javax.crypto.AEADBadTagException',
          'javax.crypto.BadPaddingException',
          'javax.crypto.IllegalBlockSizeException',
          'java.security.UnrecoverableKeyException',
          'android.security.keystore.KeyPermanentlyInvalidatedException',
        ]) {
          expect(
            await failureOf(_android(cls), read),
            SecureStoreFailure.corrupt,
          );
          expect(
            await failureOf(_android(cls), list),
            SecureStoreFailure.corrupt,
          );
          expect(
            await failureOf(_android(cls), write),
            SecureStoreFailure.unavailable,
          );
        }
      },
    );

    test('Android: user not authenticated is locked', () async {
      expect(
        await failureOf(
          _android('android.security.keystore.UserNotAuthenticatedException'),
          read,
        ),
        SecureStoreFailure.locked,
      );
    });

    test('Android: anything else is unavailable', () async {
      expect(
        await failureOf(_android('java.security.KeyStoreException'), read),
        SecureStoreFailure.unavailable,
      );
    });

    test('no platform implementation is unavailable', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
      final e = await _failure(FlutterSecureKeyValueStore().read('k'));
      expect(
        e,
        isA<SecureStoreException>().having(
          (e) => e.failure,
          'failure',
          SecureStoreFailure.unavailable,
        ),
      );
    });
  });

  test('toString names nothing stored', () async {
    final store = FlutterSecureKeyValueStore();
    await store.write('golpo.plugin.a.b.k', _secret);
    expect('$store', isNot(contains(_secret)));
    expect('$store', isNot(contains('golpo.plugin')));
  });
}
