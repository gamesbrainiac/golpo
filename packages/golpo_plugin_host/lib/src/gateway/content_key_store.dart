/// Host-owned content keys (task 4.5 of add-plugin-runtime; plugin-host-api
/// spec, "Content-key descriptors"; design D6 and W6).
///
/// When `PluginGateway.getDownload` accepts a descriptor that carries a
/// `ContentKey` for a library book, the key is kept here, in the same
/// platform secure store as `host.secureStorage`, under
/// `golpo.book.<bookId>.key` ([contentKeyItemName]). The downloader (and
/// later the player) reads it back with [ContentKeyStore.read] and deletes
/// it with [ContentKeyStore.delete] when the download completes or is
/// cancelled, or the book is deleted (add-search-and-downloads design).
///
/// ## Out of every plugin's reach
///
/// * Plugin secure storage names are `golpo.plugin.<pluginId>.<key>` and
///   `golpo.pluginindex.<pluginId>`, with keys of `A-Z a-z 0-9 _ -` only
///   (`isValidSecureStorageKey`): no plugin key, plugin id or listing can
///   name a `golpo.book.` item, whatever string a plugin passes.
/// * No host member exposes this store, so plugin code can neither read nor
///   write a content key, and the gateway never passes a key into a plugin
///   call.
/// * A plugin's wipes (`PluginSecureStorageService.clear` after sign-out,
///   `deleteForPlugin` at removal) touch only its own prefix: content keys
///   survive plugin removal for already-downloaded books (design D6).
///
/// ## Never logged
///
/// The stored value holds the key, so it is a secret: no exception, log or
/// `toString` here shows it. The id of the plugin that supplied the key is
/// stored beside it, and [ContentKeyStore.read] registers the key and IV
/// with the [SecretRegistry] under that plugin again, so a plugin that logs
/// the key after an app restart is still redacted once the host has used
/// the key. (The gateway registers them when it accepts the descriptor.)
///
/// ## Stored value
///
/// ```text
/// {"v":1,"plugin":"<pluginId>","scheme":"aes-256-gcm","key":"<base64>","iv":"<base64>"}
/// ```
///
/// with `"perFile":true` and no `iv` for a per-file key (the
/// per-file IVs stay with the descriptor's files, which the downloader
/// keeps). A value that cannot be decrypted or read back as a valid key is
/// deleted and reads as absent.
///
/// ## Book ids
///
/// A book id follows the secure-storage key rule (1 to
/// `maxSecureStorageKeyChars` characters of `A-Z a-z 0-9 _ -`; library ids
/// are UUIDs), so `golpo.book.<bookId>.key` names exactly one book and no
/// id can reach another item. Anything else is an [ArgumentError].
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';

import '../logging/secret_registry.dart';
import '../services/secure_key_value_store.dart';
import '../services/secure_storage_service.dart' show isValidSecureStorageKey;

/// The prefix of every content-key item.
const String contentKeyItemPrefix = 'golpo.book.';

/// The stored name of [bookId]'s content key: `golpo.book.<bookId>.key`.
/// Throws [ArgumentError] for an invalid book id.
String contentKeyItemName(String bookId) {
  _checkBookId(bookId);
  return '$contentKeyItemPrefix$bookId.key';
}

/// Whether [bookId] can name a content key (see the library documentation).
bool isValidContentKeyBookId(Object? bookId) => isValidSecureStorageKey(bookId);

void _checkBookId(String bookId) {
  if (!isValidContentKeyBookId(bookId)) {
    // Never echo the value: it may come from anywhere.
    throw ArgumentError.value('(hidden)', 'bookId', 'not a valid book id');
  }
}

/// See the library documentation.
final class ContentKeyStore {
  /// Keys live in [store]; [secrets], when given, learns every key read.
  ContentKeyStore({required this._store, this._secrets});

  final SecureKeyValueStore _store;
  final SecretRegistry? _secrets;

  /// Stores [key] for [bookId], replacing any key the book had. [pluginId]
  /// is the plugin whose descriptor supplied it. Throws [ArgumentError] for
  /// an invalid book id and [SecureStoreException] when the store fails
  /// (nothing is changed then).
  Future<void> save(String bookId, ContentKey key, {required String pluginId}) {
    final name = contentKeyItemName(bookId);
    final iv = key.iv;
    return _store.write(
      name,
      jsonEncode({
        'v': 1,
        'plugin': pluginId,
        'scheme': key.scheme.wireName,
        'key': base64.encode(key.key),
        if (iv != null) 'iv': base64.encode(iv),
        if (key.perFile) 'perFile': true,
      }),
    );
  }

  /// [bookId]'s content key, or null when it has none. An item that cannot
  /// be decrypted or decoded is deleted (best effort) and reads as null.
  /// Throws [ArgumentError] for an invalid book id and
  /// [SecureStoreException] when the store is locked or unavailable.
  Future<ContentKey?> read(String bookId) async {
    final name = contentKeyItemName(bookId);
    String? raw;
    try {
      raw = await _store.read(name);
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) rethrow;
      await _tryDelete(name);
      return null;
    }
    if (raw == null) return null;
    final decoded = _decode(raw);
    if (decoded == null) {
      await _tryDelete(name);
      return null;
    }
    final (:pluginId, :key) = decoded;
    final secrets = _secrets;
    if (secrets != null && pluginId != null) {
      secrets.addBytes(pluginId, key.key);
      final iv = key.iv;
      if (iv != null) secrets.addBytes(pluginId, iv);
    }
    return key;
  }

  /// Deletes [bookId]'s content key; deleting a missing key succeeds.
  /// Throws [ArgumentError] for an invalid book id and
  /// [SecureStoreException] when the store fails.
  Future<void> delete(String bookId) =>
      _store.delete(contentKeyItemName(bookId));

  Future<void> _tryDelete(String name) async {
    try {
      await _store.delete(name);
    } on SecureStoreException {
      // Read as absent anyway; the next save overwrites it.
    }
  }

  /// The stored value as a key, or null when it is not one this store
  /// wrote (checked with the descriptor's own base64 and length rules, so
  /// the [ContentKey] constructor cannot throw).
  static ({String? pluginId, ContentKey key})? _decode(String raw) {
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?> || json['v'] != 1) return null;
    final scheme = switch (json['scheme']) {
      final String s => ContentKeyScheme.fromWireName(s),
      _ => null,
    };
    final keyText = json['key'];
    final ivText = json['iv'];
    final perFile = json['perFile'] == true;
    if (scheme == null || keyText is! String) return null;
    final key = decodeContentKeyBytes(keyText, scheme.keyLength).bytes;
    if (key == null) return null;
    List<int>? iv;
    if (perFile) {
      if (ivText != null) return null;
    } else {
      if (ivText is! String) return null;
      iv = decodeContentKeyBytes(ivText, scheme.ivLength).bytes;
      if (iv == null) return null;
    }
    final plugin = json['plugin'];
    return (
      pluginId: plugin is String ? plugin : null,
      key: ContentKey(scheme: scheme, key: key, iv: iv, perFile: perFile),
    );
  }

  /// Never shows a key.
  @override
  String toString() => 'ContentKeyStore()';
}
