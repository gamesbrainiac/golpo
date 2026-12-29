// The gate's way into the device journey "mock-store-slow" (see
// journey_on_host.dart and mock_store_on_host.dart).
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import 'mock_store_on_host.dart';

void main() => mockStoreJourneyOnHost(
  'a slow store is waited for, one that is too slow is not',
  'mock-store-slow',
  (result, log) {
    expect(log.count('POST /v1/purchases'), 1, reason: 'asked to buy once');
    expect(log.count('POST /v1/purchases 201'), 1);
  },
);
