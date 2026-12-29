// The gate's way into the device journey "mock-store-rate-limit" (see
// journey_on_host.dart and mock_store_on_host.dart).
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import 'mock_store_on_host.dart';

void main() => mockStoreJourneyOnHost(
  'a store that asks to wait is asked again later',
  'mock-store-rate-limit',
  (result, log) {
    expect(log.count('GET /v1/titles 429'), 1, reason: 'not asked meanwhile');
    expect(log.count('POST /v1/purchases'), 1, reason: 'asked to buy once');
    expect(log.count('POST /v1/purchases 201'), 1);
  },
);
