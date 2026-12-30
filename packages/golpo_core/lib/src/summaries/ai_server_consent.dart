/// The user's agreement that book text goes to an AI server (add-book-summaries
/// design D4 and D14).
library;

import 'ai_server_address.dart';

/// An agreement for one scheme, host and port. It holds for every book.
///
/// Without it no `SummaryModel` can be had from the AI client, so nobody can
/// forget to ask. It is made in one place, `AiServerSettings.giveConsent`,
/// which `test/summaries/plain_http_guard_test.dart` holds.
final class AiServerConsent {
  const AiServerConsent._(this._origin);

  /// The user has seen which text goes to [address], and agreed.
  AiServerConsent.givenFor(AiServerAddress address) : this._(address.origin);

  /// Reads what [toStored] wrote. Any other text covers no address.
  ///
  /// The unusual name lets the guard find every use, also `.consentFromStored`.
  const AiServerConsent.consentFromStored(String stored) : this._(stored);

  final String _origin;

  String toStored() => _origin;

  /// Whether the user agreed to send text to [address].
  bool covers(AiServerAddress address) => address.origin == _origin;

  /// Without the address, so that none ends up in a log by accident.
  @override
  String toString() => 'AiServerConsent(hidden)';
}
