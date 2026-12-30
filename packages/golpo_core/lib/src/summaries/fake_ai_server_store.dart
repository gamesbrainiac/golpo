/// An [AiServerStore] in memory, for tests.
library;

import 'ai_server_settings.dart';

final class FakeAiServerStore implements AiServerStore {
  String? address;
  String? token;
  String? consent;

  @override
  Future<String?> readAddress() async => address;

  @override
  Future<void> writeAddress(String? address) async => this.address = address;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeToken(String? token) async => this.token = token;

  @override
  Future<String?> readConsent() async => consent;

  @override
  Future<void> writeConsent(String? consent) async => this.consent = consent;
}
