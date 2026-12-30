/// The one file of the app that makes the client for the user's own AI server
/// (add-book-summaries design D1, D2 and D17).
///
/// The client may use plain HTTP on the home network, which nothing else in
/// Golpo may. `packages/golpo_core/test/summaries/plain_http_guard_test.dart`
/// therefore lists its callers by name, and this file is the only one of the
/// app on that list: everything else asks [aiServerConnectorProvider].
///
/// Android: an app that targets API 37 or later must hold
/// `ACCESS_LOCAL_NETWORK` before it may reach a computer in the home network.
/// Golpo targets a lower one today. When `targetSdkVersion` reaches 37, the
/// manifest has to declare the permission and it has to be asked for before
/// [AiServerConnection.models] and [AiServerConnection.model] are used
/// (SUM-203). iOS asks by itself at the first connection, with the text of
/// `NSLocalNetworkUsageDescription` in `Info.plist`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/summaries_io.dart';

/// What the app asks of an AI server.
abstract interface class AiServerConnection {
  /// The names of its models. Sends no book text, so it needs no consent.
  Future<List<String>> models({CancelToken? cancel});

  /// The model [name], to which book text can be sent. [consent] must be for
  /// the address of this connection.
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  });
}

/// Makes the connection to an address with the token entered for it.
typedef AiServerConnector = AiServerConnection Function(
  AiServerAddress address,
  AiServerToken? token,
);

/// How the app reaches an AI server. Tests lead it to a loopback server.
final aiServerConnectorProvider = Provider<AiServerConnector>(
  (ref) => connectToAiServer,
);

/// The real connection, over the client of `golpo_core`.
AiServerConnection connectToAiServer(
  AiServerAddress address,
  AiServerToken? token,
) => _ClientConnection(AiServerClient(address, token: token));

final class _ClientConnection implements AiServerConnection {
  const _ClientConnection(this._client);

  final AiServerClient _client;

  @override
  Future<List<String>> models({CancelToken? cancel}) =>
      _client.models(cancel: cancel);

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) => _client.model(name, consent: consent, contextTokens: contextTokens);
}
