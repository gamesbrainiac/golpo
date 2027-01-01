/// TEST ONLY: a company's AI server that is not reached over the internet: the
/// connection is a stand-in that records what it was asked, so that no test
/// sends a request, and none sends a key.
library;

import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the app asked of the company's address.
typedef CompanyCall = ({AiServerAddress address, String? authorization});

/// Lists [models] for every address and records each call.
final class FakeCompany {
  FakeCompany(this.models);

  final List<String> models;
  final calls = <CompanyCall>[];

  AiServerConnection connect(AiServerAddress address, AiServerToken? token) =>
      _Connection(this, address, token);
}

final class _Connection implements AiServerConnection {
  const _Connection(this._company, this._address, this._token);

  final FakeCompany _company;
  final AiServerAddress _address;
  final AiServerToken? _token;

  @override
  Future<List<String>> models({CancelToken? cancel}) async {
    _company.calls.add((
      address: _address,
      authorization: _token?.headerFor(_address),
    ));
    return _company.models;
  }

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) => _NoText(name, contextTokens);
}

/// The company of the running scenario, for steps that share it.
FakeCompany? scenarioCompany;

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
