/// The user's agreement that book text goes to an AI server (add-book-summaries
/// design D4 and D14).
library;

import 'ai_company.dart';
import 'ai_server_address.dart';

/// An agreement for one scheme, host and port. It holds for every book.
///
/// Without it no `SummaryModel` can be had from the AI client, so nobody can
/// forget to ask. It is made in one place, `AiServerSettings.giveConsent`,
/// which `test/summaries/plain_http_guard_test.dart` holds.
final class AiServerConsent {
  const AiServerConsent._(this._origin);

  /// The user has seen which text goes to [address], and agreed.
  AiServerConsent.givenFor(AiServerAddress address) : this._(_formFor(address));

  /// Reads what [toStored] wrote. Any other text covers no address.
  ///
  /// The unusual name lets the guard find every use, also `.consentFromStored`.
  const AiServerConsent.consentFromStored(String stored) : this._(stored);

  final String _origin;

  /// What is stored for [address]: the origin alone for a server of the
  /// user's own, so that an agreement of the first version still holds there;
  /// for a company the origin and the company's id, so that an agreement made
  /// for an own server at the company's address does not count (task 5.1): the
  /// question that was answered did not name the company.
  static String _formFor(AiServerAddress address) =>
      switch (AiCompany.forAddress(address)) {
        final company? => '${address.origin}#company=${company.id}',
        null => address.origin,
      };

  String toStored() => _origin;

  /// Whether the user agreed to send text to [address].
  bool covers(AiServerAddress address) => _formFor(address) == _origin;

  /// Without the address, so that none ends up in a log by accident.
  @override
  String toString() => 'AiServerConsent(hidden)';
}
