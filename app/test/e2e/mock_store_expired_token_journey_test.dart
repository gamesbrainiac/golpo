// The gate's way into the device journey "mock-store-expired-token" (see
// journey_on_host.dart and mock_store_on_host.dart).
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import 'mock_store_on_host.dart';

void main() => mockStoreJourneyOnHost(
  'an expired token is renewed and one credit spent',
  'mock-store-expired-token',
  (result, log) {
    expect(log.count('GET /v1/account 401'), 1, reason: 'the first request');
    expect(log.count('POST /oauth/token 200'), 2, reason: 'sign-in, renewal');
    expect(log.count('POST /v1/purchases'), 1, reason: 'asked to buy once');
    expect(log.count('POST /v1/purchases 201'), 1);
  },
);
