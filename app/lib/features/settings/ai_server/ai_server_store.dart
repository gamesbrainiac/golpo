/// Where the app keeps the user's AI server (add-book-summaries design D3, D4,
/// D7 and D17).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Where a server was reached. After [home] iOS has asked about the home
/// network and the user has allowed it.
enum AiServerReached { home, elsewhere }

/// Keeps all six values (address, token, consent, model, context size and
/// whether it was reached) in the secure storage of the device.
///
/// Only the token is a secret. The other five are here because this is the one
/// place that no backup takes: Golpo's own backup reads the library database,
/// Android's backup rules exclude the files of the secure storage, and on iOS
/// its items never leave the device (`flutter_secure_key_value_store.dart`).
///
/// A [SecureStoreException] names only the kind of failure, never a key or a
/// value. An item that can no longer be decrypted counts as not there, so the
/// user can enter it again.
final class SecureAiServerStore implements AiServerStore {
  const SecureAiServerStore(this._store);

  final SecureKeyValueStore _store;

  static const _prefix = 'golpo.ai-server';
  static const _address = '$_prefix.address';
  static const _token = '$_prefix.token';
  static const _consent = '$_prefix.consent';
  static const _model = '$_prefix.model';
  static const _context = '$_prefix.context';
  static const _reached = '$_prefix.reached';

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

  /// Deletes everything an earlier install left behind, the token first.
  Future<void> wipe() async {
    for (final key in [
      _token,
      _consent,
      _address,
      _model,
      _context,
      _reached,
    ]) {
      await _store.delete(key);
    }
  }

  Future<String?> _read(String key) async {
    try {
      return await _store.read(key);
    } on SecureStoreException catch (e) {
      if (e.failure == SecureStoreFailure.corrupt) return null;
      rethrow;
    }
  }

  Future<void> _write(String key, String? value) =>
      value == null ? _store.delete(key) : _store.write(key, value);

  @override
  String toString() => 'SecureAiServerStore()';
}

/// What the library database remembers about the values in the secure storage:
/// that this install wrote them, that the consent was withdrawn, and the switch
/// "Prepare while charging". It names no server, and no backup takes it
/// ([aiServerRecordSettingKey], [summariesAheadSettingKey]).
final class AiServerRecord {
  const AiServerRecord(this._settings);

  final SettingsStore _settings;

  static const _kept = 'kept';
  static const _withdrawn = 'withdrawn';

  /// Whether nothing is known yet. iOS keeps keychain items when the app is
  /// deleted, but not the library, so what is stored then is an earlier
  /// install's. The same rule as for a plugin without an install record.
  Future<bool> isFreshInstall() async => await _read() == null;

  /// Whether this install ever had to do with a server; now and after each
  /// change. While it is false nobody needs to look into the secure storage.
  Stream<bool> watchIsKnown() => _settings
      .watchString(aiServerRecordSettingKey)
      .map((value) => value != null)
      .distinct();

  /// Whether a consent that is still stored counts for nothing.
  Future<bool> isWithdrawn() async => await _read() == _withdrawn;

  Future<void> markKept() =>
      _settings.setString(aiServerRecordSettingKey, _kept);

  Future<void> markWithdrawn() =>
      _settings.setString(aiServerRecordSettingKey, _withdrawn);

  /// Whether "Prepare while charging" is on (design D11); now and after each
  /// change. Off until the user turns it on.
  Stream<bool> watchPreparing() => _settings
      .watchString(summariesAheadSettingKey)
      .map((value) => value == 'true')
      .distinct();

  /// Turns "Prepare while charging" on or off.
  Future<void> setPreparing({required bool on}) =>
      _settings.setBool(summariesAheadSettingKey, on);

  /// Turns it off with the server the user turned it on for.
  Future<void> stopPreparing() => _settings.remove(summariesAheadSettingKey);

  Future<String?> _read() => _settings.getString(aiServerRecordSettingKey);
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
