/// The stored address, token and consent of the user's AI server
/// (add-book-summaries design D3 and D4).
library;

import 'ai_server_address.dart';
import 'ai_server_consent.dart';
import 'ai_server_failure.dart';
import 'ai_server_token.dart';

/// Where the address, the token and the consent are kept.
///
/// Requirement for every implementation (SUM-202 writes the one of the app):
/// none of the three may reach a backup or a log. That holds for the address
/// and the consent too, although they are no secrets: they name a computer of
/// the user, and a restored consent would be one that nobody gave on that
/// device. The token belongs in the secure storage of the device and nowhere
/// else. An error must not quote a stored value either.
abstract interface class AiServerStore {
  Future<String?> readAddress();

  /// Stores [address]; null removes it.
  Future<void> writeAddress(String? address);

  /// The token, from the secure storage of the device.
  Future<String?> readToken();

  /// Stores [token] in the secure storage of the device; null removes it.
  Future<void> writeToken(String? token);

  /// The consent to send text, as [AiServerConsent.toStored] gives it.
  Future<String?> readConsent();

  /// Stores [consent]; null removes it.
  Future<void> writeConsent(String? consent);
}

/// Reads and changes the AI server, and removes the token and the consent
/// whenever the scheme, host or port changes.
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

  /// The consent for the present address, or null: then the user is asked
  /// before any text is sent.
  Future<AiServerConsent?> consent() async {
    final address = await this.address();
    final stored = await _store.readConsent();
    if (address == null || stored == null) return null;
    final consent = AiServerConsent.consentFromStored(stored);
    return consent.covers(address) ? consent : null;
  }

  /// Stores that the user agreed to send text to [shown], the address the
  /// question named. If the address has changed in the meantime, the consent
  /// does not fit the new one and [consent] stays null.
  Future<void> giveConsent(AiServerAddress shown) =>
      _store.writeConsent(AiServerConsent.givenFor(shown).toStored());

  /// Checks and stores the address [typed]. Another scheme, host or port
  /// removes the token and the consent first, so that no crash in between
  /// leaves them with the new address; another path keeps them.
  Future<AiServerAddress> setAddress(String typed) async {
    final next = AiServerAddress.parse(typed);
    if ((await address())?.origin != next.origin) {
      await _store.writeToken(null);
      await _store.writeConsent(null);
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
    await _store.writeConsent(null);
    await _store.writeAddress(null);
  }
}
