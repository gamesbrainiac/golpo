import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// iOS: generic-password keychain items in a service of their own,
/// readable after the first unlock following a restart (so background
/// plugin work can run with the screen locked), never synchronised to
/// iCloud Keychain and never restored to another device
/// (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`,
/// `kSecAttrSynchronizable` false; design D6). Items of this class are not
/// in iCloud backups and an encrypted local backup restores them only to
/// the same device.
const IOSOptions golpoSecureStorageIosOptions = IOSOptions(
  accountName: 'me.nafiulis.golpo.secure-storage',
  accessibility: KeychainAccessibility.first_unlock_this_device,
  synchronizable: false,
);

/// Android: AES-GCM values whose key is wrapped by a non-exportable
/// Android Keystore RSA key (flutter_secure_storage's default ciphers), in
/// the shared-preferences files `FlutterSecureStorage.xml` and
/// `FlutterSecureKeyStorage.xml`, which the app's backup rules exclude from
/// Auto Backup and device-to-device transfer
/// (`res/xml/backup_rules.xml`, `res/xml/data_extraction_rules.xml`).
///
/// `resetOnError` is false: the package default (true) would delete every
/// stored item, of every plugin and the host's content keys, after any
/// single error. No biometrics: plugins run without the user present.
const AndroidOptions golpoSecureStorageAndroidOptions = AndroidOptions(
  resetOnError: false,
);

/// The app's [SecureKeyValueStore] over `flutter_secure_storage` (design
/// D6). Platform errors become [SecureStoreException]s that carry only a
/// failure kind ([classifySecureStorageError]); no platform message, key or
/// value is kept.
final class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  /// Uses [storage] (tests) or the app's configured instance.
  FlutterSecureKeyValueStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: golpoSecureStorageIosOptions,
            aOptions: golpoSecureStorageAndroidOptions,
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) =>
      _guard(() => _storage.read(key: key), reading: true);

  @override
  Future<void> write(String key, String value) =>
      _guard(() => _storage.write(key: key, value: value));

  @override
  Future<void> delete(String key) => _guard(() => _storage.delete(key: key));

  /// Lists through `readAll`, which also decrypts every value (on Android
  /// one undecryptable item makes it fail as a whole: reported as
  /// [SecureStoreFailure.corrupt], and the caller falls back to its index).
  /// The values are dropped at once.
  @override
  Future<Set<String>?> keysWithPrefix(String prefix) => _guard(() async {
    final all = await _storage.readAll();
    return {
      for (final k in all.keys)
        if (k.startsWith(prefix)) k,
    };
  }, reading: true);

  static Future<T> _guard<T>(
    Future<T> Function() op, {
    bool reading = false,
  }) async {
    try {
      return await op();
    } on PlatformException catch (e) {
      throw SecureStoreException(
        classifySecureStorageError(e, reading: reading),
      );
    } on Object {
      throw const SecureStoreException(SecureStoreFailure.unavailable);
    }
  }

  @override
  String toString() => 'FlutterSecureKeyValueStore()';
}

/// iOS `errSecInteractionNotAllowed`: the item's protection class is not
/// available yet (before the first unlock after a restart).
const int errSecInteractionNotAllowed = -25308;

/// iOS `errSecDecode`: the item's data could not be decoded.
const int errSecDecode = -26275;

const _androidLocked = ['UserNotAuthenticatedException'];

const _androidUndecryptable = [
  'AEADBadTagException',
  'BadPaddingException',
  'IllegalBlockSizeException',
  'UnrecoverableKeyException',
  'KeyPermanentlyInvalidatedException',
];

/// The failure kind of a flutter_secure_storage [PlatformException].
///
/// iOS reports the keychain status as `details` (code "Unexpected security
/// result code"); Android reports "Exception encountered" with the Java
/// stack trace as `details`, which names the exception classes. An item
/// that cannot be decrypted is [SecureStoreFailure.corrupt] only when
/// [reading] (a write or delete never reports it; they fail as
/// unavailable). Everything unrecognised is unavailable.
SecureStoreFailure classifySecureStorageError(
  PlatformException e, {
  required bool reading,
}) {
  final details = e.details;
  if (details is int) {
    if (details == errSecInteractionNotAllowed) {
      return SecureStoreFailure.locked;
    }
    if (reading && details == errSecDecode) return SecureStoreFailure.corrupt;
    return SecureStoreFailure.unavailable;
  }
  final text = '${e.message ?? ''}\n${details is String ? details : ''}';
  if (_androidLocked.any(text.contains)) return SecureStoreFailure.locked;
  if (reading && _androidUndecryptable.any(text.contains)) {
    return SecureStoreFailure.corrupt;
  }
  return SecureStoreFailure.unavailable;
}
