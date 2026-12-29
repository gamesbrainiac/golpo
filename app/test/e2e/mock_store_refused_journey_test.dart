// The gate's way into the device journey "mock-store-refused" (see
// journey_on_host.dart and mock_store_on_host.dart).
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import 'mock_store_on_host.dart';

void main() => mockStoreJourneyOnHost(
  'a credit that the store refuses is not spent',
  'mock-store-refused',
  (result, log) {
    expect(log.count('POST /v1/purchases 402'), 1);
    expect(log.count('POST /v1/purchases'), 1, reason: 'not tried again');
    expect(log.count('GET /v1/downloads/'), 0);
  },
);
