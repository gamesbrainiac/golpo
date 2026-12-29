/// The stored address and token of the user's AI server (add-book-summaries
/// design D3).
library;

import 'ai_server_address.dart';
import 'ai_server_failure.dart';
import 'ai_server_token.dart';

/// Where the address and the token are kept. Neither may reach a backup or a
/// log.
abstract interface class AiServerStore {
  Future<String?> readAddress();

  /// Stores [address]; null removes it.
  Future<void> writeAddress(String? address);

  /// The token, from the secure storage of the device.
  Future<String?> readToken();

  /// Stores [token] in the secure storage of the device; null removes it.
  Future<void> writeToken(String? token);
}

/// Reads and changes the AI server, and removes the token whenever the scheme,
/// host or port changes.
final class AiServerSettings {
  const AiServerSettings(this._store);

  final AiServerStore _store;

  /// The address, or null when none is set up (or a damaged one is stored).
  Future<AiServerAddress?> address() async {
    final stored = await _store.readAddress();
    if (stored == null) return null;
    try {
      return AiServerAddress.parse(stored);
    } on AiServerException {
      return null;
    }
  }

  /// The token for the present address, or null.
  Future<AiServerToken?> token() async {
    final address = await this.address();
    final stored = await _store.readToken();
    if (address == null || stored == null) return null;
    final token = AiServerToken.fromStored(stored);
    return token?.headerFor(address) == null ? null : token;
  }

  /// Checks and stores the address [typed]. Another scheme, host or port
  /// removes the token first, so that no crash in between leaves it with the
  /// new address; another path keeps it.
  Future<AiServerAddress> setAddress(String typed) async {
    final next = AiServerAddress.parse(typed);
    if ((await address())?.origin != next.origin) {
      await _store.writeToken(null);
    }
    await _store.writeAddress('${next.base}');
    return next;
  }

  /// Stores the token [typed] for the present address; an empty one removes
  /// it. Fails with [AiServerFailure.invalidAddress] without an address.
  Future<void> setToken(String typed) async {
    if (typed.isEmpty) return _store.writeToken(null);
    final address = await this.address();
    if (address == null) {
      throw const AiServerException(AiServerFailure.invalidAddress);
    }
    await _store.writeToken(AiServerToken.parse(typed, address).toStored());
  }

  /// Removes everything, the token first.
  Future<void> remove() async {
    await _store.writeToken(null);
    await _store.writeAddress(null);
  }
}
