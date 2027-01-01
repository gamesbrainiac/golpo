/// TEST ONLY: an AI server at any address, also an https one, that is not
/// reached: the connection is a stand-in that records what it was asked, so that
/// no test sends a request, and none sends a token.
library;

import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the app asked of an address.
typedef FakeAiCall = ({AiServerAddress address, String? authorization});

/// Lists [models] for every address and records each call.
final class FakeAiConnector {
  FakeAiConnector(this.models);

  final List<String> models;
  final calls = <FakeAiCall>[];

  AiServerConnection connect(AiServerAddress address, AiServerToken? token) =>
      _Connection(this, address, token);
}

final class _Connection implements AiServerConnection {
  const _Connection(this._connector, this._address, this._token);

  final FakeAiConnector _connector;
  final AiServerAddress _address;
  final AiServerToken? _token;

  @override
  Future<List<String>> models({CancelToken? cancel}) async {
    _connector.calls.add((
      address: _address,
      authorization: _token?.headerFor(_address),
    ));
    return _connector.models;
  }

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) => _NoText(name, contextTokens);
}

/// A model that refuses to be asked: no book text goes out in these tests.
final class _NoText implements SummaryModel {
  const _NoText(this.name, this.contextTokens);

  @override
  final String name;

  @override
  final int contextTokens;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) => throw UnimplementedError('no book text goes out in these tests');
}
