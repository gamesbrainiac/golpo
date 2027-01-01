/// Where the app keeps the values of an AI source (add-book-summaries design
/// D3, D4, D7, D17 and D22). Which sources there are: `ai_source_list.dart`.
library;

import 'package:golpo/features/settings/ai_server/ai_source_list.dart'
    show firstAiSourceId;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Where a server was reached. After [home] iOS has asked about the home
/// network and the user has allowed it.
enum AiServerReached { home, elsewhere }

/// Keeps the values of one AI source (design D22): address, token, consent,
/// model, context size, whether it was reached, and its name. All of them are
/// in the secure storage of the device, each under a key with the id of the
/// source, so nothing of one source is ever read for another.
///
/// Only the token is a secret. The others are here because this is the one
/// place that no backup takes: Golpo's own backup reads the library database,
/// Android's backup rules exclude the files of the secure storage, and on iOS
/// its items never leave the device (`flutter_secure_key_value_store.dart`).
///
/// A [SecureStoreException] names only the kind of failure, never a key or a
/// value. An item that can no longer be decrypted counts as not there, so the
/// user can enter it again.
final class SecureAiServerStore implements AiServerStore {
  /// The values of the source [id].
  const SecureAiServerStore(this._store, String id) : _prefix = '$_all$id.';

  /// Where the one server was kept before there were several sources.
  const SecureAiServerStore.before(this._store) : _prefix = _all;

  final SecureKeyValueStore _store;
  final String _prefix;

  static const _all = 'golpo.ai-server.';
  static const _token = 'token';
  static const _consent = 'consent';
  static const _address = 'address';
  static const _model = 'model';
  static const _context = 'context';
  static const _reached = 'reached';
  static const _name = 'name';

  /// The token first: nothing is deleted or wiped before it. The name last, so
  /// that a removal that failed can still be named.
  static const _items = [
    _token,
    _consent,
    _address,
    _model,
    _context,
    _reached,
    _name,
  ];

  @override
  Future<String?> readAddress() => _read(_address);

  @override
  Future<void> writeAddress(String? address) => _write(_address, address);

  @override
  Future<String?> readToken() => _read(_token);

  @override
  Future<void> writeToken(String? token) => _write(_token, token);

  @override
  Future<String?> readConsent() => _read(_consent);

  @override
  Future<void> writeConsent(String? consent) => _write(_consent, consent);

  /// The name of the chosen model.
  Future<String?> readModel() => _read(_model);

  /// Stores the chosen [model]; null removes it.
  Future<void> writeModel(String? model) => _write(_model, model);

  /// The context size the user chose, or null for the default. Anything that
  /// is not one of [aiServerContextSizes] counts as not chosen.
  Future<int?> readContextTokens() async {
    final tokens = int.tryParse(await _read(_context) ?? '');
    return aiServerContextSizes.contains(tokens) ? tokens : null;
  }

  /// Stores the context size; null goes back to the default.
  Future<void> writeContextTokens(int? tokens) =>
      _write(_context, tokens?.toString());

  /// Where the server was when iOS let Golpo reach it, or null when that has
  /// not happened yet at this address.
  Future<AiServerReached?> readReached() async =>
      AiServerReached.values.asNameMap()[await _read(_reached)];

  /// Stores where the server was reached; null removes it.
  Future<void> writeReached(AiServerReached? where) =>
      _write(_reached, where?.name);

  /// What the source is called in the list. It can hold the host.
  Future<String?> readName() => _read(_name);

  /// Stores the name.
  Future<void> writeName(String? name) => _write(_name, name);

  /// Deletes everything of this source, the token first.
  Future<void> delete() async {
    for (final item in _items) {
      await _store.delete('$_prefix$item');
    }
  }

  /// Copies everything to [next] and checks each copy. Changes nothing here,
  /// so it can be done again after a failure at any point.
  Future<void> copyTo(SecureAiServerStore next) async {
    for (final item in _items) {
      final value = await _read(item);
      await next._write(item, value);
      if (await next._read(item) != value) {
        throw const SecureStoreException(SecureStoreFailure.unavailable);
      }
    }
  }

  /// Deletes every source an earlier install left behind, the tokens first. It
  /// asks the storage for the keys, because the list of the sources went with
  /// the library.
  ///
  /// A storage that cannot list its keys, or not while an item in it is
  /// damaged, leaves the sources of which no id is known. Nothing finds those
  /// again: ids are random and not used twice.
  static Future<void> wipeAll(SecureKeyValueStore store) async {
    Set<String>? listed;
    try {
      listed = await store.keysWithPrefix(_all);
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) rethrow;
    }
    final keys = {
      for (final item in _items) ...[
        '$_all$item',
        '$_all$firstAiSourceId.$item',
      ],
      ...?listed,
    };
    for (final key in [
      ...keys.where((key) => key.endsWith(_token)),
      ...keys.where((key) => !key.endsWith(_token)),
    ]) {
      await store.delete(key);
    }
  }

  Future<String?> _read(String item) async {
    try {
      return await _store.read('$_prefix$item');
    } on SecureStoreException catch (e) {
      if (e.failure == SecureStoreFailure.corrupt) return null;
      rethrow;
    }
  }

  Future<void> _write(String item, String? value) => value == null
      ? _store.delete('$_prefix$item')
      : _store.write('$_prefix$item', value);

  @override
  String toString() => 'SecureAiServerStore()';
}

/// The context sizes to choose from: Golpo's cautious default (D7) and the
/// usual steps above it. The last one is a little under what models "with 1M"
/// take (D21).
const aiServerContextSizes = [
  defaultContextTokens,
  8192,
  16384,
  32768,
  65536,
  131072,
  262144,
  524288,
  1000000,
];
